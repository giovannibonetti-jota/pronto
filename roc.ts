// Roc cells (docs/roc.md): every `<name>.roc` app in shell/handlers or
// computations becomes the module `<name>.js` beside it, which names its entry
// in the directory's one `roc-cells.wasm` and whose body refuses to run, so a
// terminal or a compute service that does not know cells fails where it would
// use one. Everything that already reads those modules by their `.js` path
// reads a cell's unchanged; the bundle compiles the codec and the runtime once
// for every cell in the directory.
import { BUNDLE, HEADER, IMPORTS } from "./roc/cell.js";
import { meter, withCustom } from "./roc/fuel.ts";

const PLATFORM = new URL("./roc/platform/", import.meta.url);
const PLATFORM_FILES = ["main.roc", "Pronto.roc", "Wire.roc", "Value.roc", "Text.roc", "Unicode.roc", "host.zig", "targets/wasm32/host.wasm"];
const EMITTED = "// Emitted by pronto from";
const EMITTED_ROC = "# Emitted by pronto from";
/** Every cell header, this version's and earlier ones, so a cell module from
 * an older pronto is rewritten rather than taken for Jessie. */
const ANY_CELL = "// roc-cell:";

async function roc(args: string[], cwd: string): Promise<string> {
  const out = await new Deno.Command("roc", { args, cwd, stdout: "piped", stderr: "piped" }).output();
  const text = new TextDecoder().decode(out.stdout) + new TextDecoder().decode(out.stderr);
  // `roc build` writes a module even when the program has errors, which
  // crashes where it is called; `roc check`'s exit code is the verdict.
  if (!out.success) throw new Error(`roc ${args.join(" ")} failed in ${cwd}:\n${text}`);
  return text;
}

/** The custom section a bundle names its build's inputs in: a bundle whose
 * inputs are unchanged is not rebuilt, since `roc build` caches nothing and
 * takes most of `generate`'s Roc time. */
const INPUTS = "pronto-inputs";

async function inputsOf(files: Record<string, Uint8Array | string>): Promise<string> {
  const version = (await roc(["version"], ".")).trim();
  const parts = [version, ...Object.keys(files).sort().flatMap((name) => [name, files[name]])];
  const bytes = parts.map((p) => typeof p === "string" ? new TextEncoder().encode(p) : p);
  const all = new Uint8Array(bytes.reduce((n, b) => n + 8 + b.length, 0));
  let at = 0;
  for (const b of bytes) {
    new DataView(all.buffer).setFloat64(at, b.length);
    all.set(b, at + 8);
    at += 8 + b.length;
  }
  return Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256", all)), (b) => b.toString(16).padStart(2, "0")).join("");
}

function builtFrom(bundle: Uint8Array | null): string | null {
  if (bundle === null) return null;
  const [section] = WebAssembly.Module.customSections(new WebAssembly.Module(bundle as Uint8Array<ArrayBuffer>), INPUTS);
  return section === undefined ? null : new TextDecoder().decode(section);
}

async function readIf(path: string): Promise<Uint8Array | null> {
  try {
    return await Deno.readFile(path);
  } catch (e) {
    if (e instanceof Deno.errors.NotFound) return null;
    throw e;
  }
}

async function writeIfChanged(path: string, bytes: Uint8Array) {
  const had = await readIf(path);
  if (had !== null && had.length === bytes.length && had.every((b, i) => b === bytes[i])) return;
  await Deno.mkdir(path.slice(0, path.lastIndexOf("/")), { recursive: true });
  await Deno.writeFile(path, bytes);
}

/** Where cells live, and the body their module refuses in: a handler is
 * loaded and then called, a computation fails as it is imported. */
const PLACES: Record<string, (name: string) => string> = {
  "shell/handlers": (name) => `({ context, event }, params) => {
  throw new Error("${name} is a Roc cell, and this terminal runs no Roc");
};
`,
  computations: (name) => `throw new Error("${name} is a Roc cell, and this compute service runs no Roc");
`,
};

/** The module a cell becomes: its entry's name and a refusing body. */
export function cellModule(place: string, name: string): string {
  return `${HEADER}${name}\n${EMITTED} ${name}.roc (docs/roc.md); do not edit.\n${PLACES[place](name)}`;
}

/** A cell's module in the bundle: a type module named for it. */
const moduleOf = (name: string) => `Cell${name.split(/[-_]/).map((w) => w.charAt(0).toUpperCase() + w.slice(1)).join("")}`;

/**
 * The bundle's sources: each app turned into a type module whose `handle` is
 * the app's, beside the modules the apps share, and one app that calls a
 * cell by name. A call is the cell's name, a newline, and its input in Wire.
 */
function bundleSources(apps: Record<string, string>, shared: string[]): Record<string, string> {
  const files: Record<string, string> = {};
  const names = Object.keys(apps).sort();
  for (const name of names) {
    const mod = moduleOf(name);
    if (shared.includes(`${mod}.roc`) || names.some((n) => n !== name && moduleOf(n) === mod) || mod === "Cells") {
      throw new Error(`${name}.roc's bundle module ${mod} collides with another; rename one`);
    }
    const body = apps[name].replace(/^\s*app\b[^\n]*\n/, "").replace(/(?<![.\w])handle\b/g, "cell_handle");
    files[`${mod}.roc`] = `${body}\n${mod} :: [].{\n    handle : Str -> Str\n    handle = cell_handle\n}\n`;
  }
  files["Cells.roc"] = `app [handle] { pf: platform "./platform/main.roc" }

${names.map((n) => `import ${moduleOf(n)}`).join("\n")}

handle : Str -> Str
handle = |call|
    match Str.split_first(call, "\\n") {
        Ok({ before, after }) =>
            match before {
${names.map((n) => `                "${n}" => ${moduleOf(n)}.handle(after)`).join("\n")}
                _ => crash "no Roc cell named \${before}"
            }
        Err(NotFound) => crash "a cell call is its name, a newline and its input"
    }
`;
  return files;
}

/** Column types a row's JSON carries as Roc decodes it; a column of any other
 * type is left out of its record, which then ignores it, as it does any key
 * it does not name. */
const COLUMN: Record<string, string> = {
  string: "Str", uuid: "Str", timestamp: "Str", date: "Str", text: "Str",
  int32: "I32", int64: "I64", bool: "Bool", boolean: "Bool", float: "F64", double: "F64",
};
const KEYWORDS = new Set(["if", "else", "match", "import", "expect", "crash", "dbg", "var", "return", "for", "while", "and", "or", "as", "app", "platform", "module", "where"]);

/**
 * `Rows.roc`: a record per entity of the app's schema (`shell/shell.json`, as
 * the last generation wrote it), so a cell names `Rows.DeliveryDraft` rather
 * than restating its columns. A column that may be absent is
 * `Try(_, [Missing])`. Null if the app has no schema yet.
 */
export async function rowTypes(appDir: string): Promise<string | null> {
  const shell = await readIf(`${appDir}/shell/shell.json`);
  if (shell === null) return null;
  const schema: Record<string, { fields?: { name: string; type: string; required?: boolean }[] }> = JSON.parse(new TextDecoder().decode(shell)).schema ?? {};
  const pascal = (name: string) => name.split(/[-_]/).map((w) => w.charAt(0).toUpperCase() + w.slice(1)).join("");
  const records = Object.keys(schema).sort().filter((e) => /^[a-z][a-z0-9_]*$/.test(e)).map((entity) => {
    const fields = (schema[entity].fields ?? [])
      .filter((f) => COLUMN[f.type] !== undefined && /^[a-z][a-z0-9_]*$/.test(f.name) && !KEYWORDS.has(f.name))
      .map((f) => `${f.name} : ${f.required ? COLUMN[f.type] : `Try(${COLUMN[f.type]}, [Missing])`}`);
    // One line a record: no column can start a line that reads as an app header.
    return `    ${pascal(entity)} : { ${fields.join(", ")} }`;
  });
  return `${EMITTED_ROC} shell/shell.json (docs/roc.md); do not edit.
Rows := [].{
${records.join("\n")}
}
`;
}

async function listed(dir: string): Promise<{ apps: string[]; cells: string[] }> {
  const apps: string[] = [];
  const cells: string[] = [];
  try {
    for await (const e of Deno.readDir(dir)) {
      if (!e.isFile) continue;
      const text = () => Deno.readTextFile(`${dir}/${e.name}`);
      if (e.name.endsWith(".roc") && /^\s*app\b/m.test((await text()).replace(/^#.*$/gm, ""))) apps.push(e.name.slice(0, -".roc".length));
      if (e.name.endsWith(".js") && (await text()).startsWith(ANY_CELL)) cells.push(e.name.slice(0, -".js".length));
    }
  } catch (e) {
    if (!(e instanceof Deno.errors.NotFound)) throw e;
  }
  return { apps: apps.sort(), cells };
}

/**
 * Checks and tests every Roc app in the app's cell places, compiles them into
 * the place's bundle, and writes each one's module beside it. The platform the
 * apps name as `./platform/main.roc` is copied there from this pronto. Returns
 * the cells' paths.
 */
export async function rocCells(appDir: string): Promise<string[]> {
  const built: string[] = [];
  for (const place of Object.keys(PLACES)) {
    const dir = `${appDir}/${place}`;
    const { apps, cells } = await listed(dir);
    const orphans = cells.filter((s) => !apps.includes(s));
    if (orphans.length > 0) {
      throw new Error(orphans.map((s) => `${place}/${s}.js is the cell of ${place}/${s}.roc, which is gone — delete it`).join("\n"));
    }
    if (apps.length === 0) {
      if ((await readIf(`${dir}/${BUNDLE}`)) !== null) throw new Error(`${place}/${BUNDLE} bundles no Roc app — delete it`);
      continue;
    }
    if (place === "shell/handlers") {
      const rows = await rowTypes(appDir);
      if (rows !== null) await writeIfChanged(`${dir}/Rows.roc`, new TextEncoder().encode(rows));
    }
    for (const file of PLATFORM_FILES) {
      await writeIfChanged(`${dir}/platform/${file}`, await Deno.readFile(new URL(file, PLATFORM)));
    }
    const sources: Record<string, string> = {};
    await Promise.all(apps.map(async (name) => {
      const had = await readIf(`${dir}/${name}.js`);
      if (had !== null && !new TextDecoder().decode(had).startsWith(ANY_CELL)) {
        throw new Error(`${place}/${name}.roc and the Jessie ${place}/${name}.js are one module written twice — delete one`);
      }
      // Each app is checked and tested as its author wrote it, so an error
      // names their file and not the bundle's rewrite of it.
      await roc(["check", `${name}.roc`], dir);
      await roc(["test", `${name}.roc`], dir);
      sources[name] = await Deno.readTextFile(`${dir}/${name}.roc`);
    }));
    const shared: string[] = [];
    for await (const e of Deno.readDir(dir)) {
      if (e.isFile && e.name.endsWith(".roc") && !apps.includes(e.name.slice(0, -".roc".length))) shared.push(e.name);
    }
    const inputs: Record<string, Uint8Array | string> = bundleSources(sources, shared);
    for (const file of PLATFORM_FILES) inputs[`platform/${file}`] = await Deno.readFile(new URL(file, PLATFORM));
    for (const file of shared) inputs[file] = await Deno.readFile(`${dir}/${file}`);
    // `size` builds in about a third of the time and runs about three times
    // slower (docs/roc.md#numbers): a loop's choice, never a release's default.
    const opt = Deno.env.get("PRONTO_ROC_OPT") ?? "speed";
    if (opt !== "speed" && opt !== "size") throw new Error(`PRONTO_ROC_OPT is ${opt}; it is speed or size`);
    const key = await inputsOf({ ...inputs, "--opt": opt });
    if (builtFrom(await readIf(`${dir}/${BUNDLE}`)) !== key) {
      const work = await Deno.makeTempDir();
      try {
        for (const [file, content] of Object.entries(inputs)) {
          await Deno.mkdir(`${work}/${file}`.slice(0, `${work}/${file}`.lastIndexOf("/")), { recursive: true });
          await Deno.writeFile(`${work}/${file}`, typeof content === "string" ? new TextEncoder().encode(content) : content);
        }
        await roc(["check", "Cells.roc"], work);
        await roc(["build", "--target=wasm32", `--opt=${opt}`, "Cells.roc", `--output=${work}/${BUNDLE}`], work);
        const wasm = withCustom(meter(await Deno.readFile(`${work}/${BUNDLE}`)), INPUTS, key);
        const reached = WebAssembly.Module.imports(new WebAssembly.Module(wasm))
          .map((i) => `${i.module}.${i.name}`)
          .filter((i) => !IMPORTS.includes(i));
        if (reached.length > 0) throw new Error(`${place}/${BUNDLE} imports ${reached.join(", ")}; a cell may import only ${IMPORTS.join(", ")}`);
        await writeIfChanged(`${dir}/${BUNDLE}`, wasm);
      } finally {
        await Deno.remove(work, { recursive: true });
      }
    }
    for (const name of apps) {
      await writeIfChanged(`${dir}/${name}.js`, new TextEncoder().encode(cellModule(place, name)));
      built.push(`${place}/${name}.js`);
    }
  }
  return built.sort();
}

// A watch session syncs a rebuilt bundle like any static (docs/pronto-hmr.md),
// and compiles nothing: `deno run -A roc.ts <appDir>` rebuilds the cells alone.
if (import.meta.main) {
  if (Deno.args.length !== 1) throw new Error("usage: roc.ts <appDir>");
  console.log((await rocCells(Deno.args[0])).join("\n"));
}
