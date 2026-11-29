// Roc cells (docs/roc.md): every `<name>.roc` app in shell/handlers or
// computations becomes the module `<name>.js` beside it, whose header carries
// the wasm and whose body refuses to run, so a terminal or a compute service
// that does not know cells fails where it would use one. Everything that
// already reads those modules by their `.js` path reads a cell's unchanged.
import { HEADER, IMPORTS } from "./roc/cell.js";

const PLATFORM = new URL("./roc/platform/", import.meta.url);
const PLATFORM_FILES = ["main.roc", "Pronto.roc", "host.zig", "targets/wasm32/host.wasm"];
const EMITTED = "// Emitted by pronto from";

async function roc(args: string[], cwd: string): Promise<string> {
  const out = await new Deno.Command("roc", { args, cwd, stdout: "piped", stderr: "piped" }).output();
  const text = new TextDecoder().decode(out.stdout) + new TextDecoder().decode(out.stderr);
  // `roc build` writes a module even when the program has errors, which
  // crashes where it is called; `roc check`'s exit code is the verdict.
  if (!out.success) throw new Error(`roc ${args.join(" ")} failed in ${cwd}:\n${text}`);
  return text;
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

function base64(bytes: Uint8Array): string {
  let s = "";
  for (let i = 0; i < bytes.length; i += 0x8000) s += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  return btoa(s);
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

/** The module a cell's wasm becomes. */
export function cellModule(place: string, name: string, wasm: Uint8Array): string {
  return `${HEADER}${base64(wasm)}\n${EMITTED} ${name}.roc (docs/roc.md); do not edit.\n${PLACES[place](name)}`;
}

async function listed(dir: string): Promise<{ apps: string[]; cells: string[] }> {
  const apps: string[] = [];
  const cells: string[] = [];
  try {
    for await (const e of Deno.readDir(dir)) {
      if (!e.isFile) continue;
      const text = () => Deno.readTextFile(`${dir}/${e.name}`);
      if (e.name.endsWith(".roc") && /^\s*app\b/m.test((await text()).replace(/^#.*$/gm, ""))) apps.push(e.name.slice(0, -".roc".length));
      if (e.name.endsWith(".js") && (await text()).startsWith(HEADER)) cells.push(e.name.slice(0, -".js".length));
    }
  } catch (e) {
    if (!(e instanceof Deno.errors.NotFound)) throw e;
  }
  return { apps: apps.sort(), cells };
}

/**
 * Checks, tests and compiles every Roc app in the app's cell places, and
 * writes its module beside it. The platform the apps name as
 * `./platform/main.roc` is copied there from this pronto. Returns the cells'
 * paths.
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
    if (apps.length === 0) continue;
    for (const file of PLATFORM_FILES) {
      await writeIfChanged(`${dir}/platform/${file}`, await Deno.readFile(new URL(file, PLATFORM)));
    }
    await Promise.all(apps.map(async (name) => {
      const js = `${dir}/${name}.js`;
      const had = await readIf(js);
      if (had !== null && !new TextDecoder().decode(had).startsWith(HEADER)) {
        throw new Error(`${place}/${name}.roc and the Jessie ${place}/${name}.js are one module written twice — delete one`);
      }
      await roc(["check", `${name}.roc`], dir);
      await roc(["test", `${name}.roc`], dir);
      const out = await Deno.makeTempFile({ suffix: ".wasm" });
      try {
        await roc(["build", "--target=wasm32", "--opt=size", `${name}.roc`, `--output=${out}`], dir);
        const wasm = await Deno.readFile(out);
        const reached = WebAssembly.Module.imports(new WebAssembly.Module(wasm))
          .map((i) => `${i.module}.${i.name}`)
          .filter((i) => !IMPORTS.includes(i));
        if (reached.length > 0) throw new Error(`${place}/${name}.roc imports ${reached.join(", ")}; a cell may import only ${IMPORTS.join(", ")}`);
        await writeIfChanged(js, new TextEncoder().encode(cellModule(place, name, wasm)));
      } finally {
        await Deno.remove(out);
      }
      built.push(`${place}/${name}.js`);
    }));
  }
  return built.sort();
}
