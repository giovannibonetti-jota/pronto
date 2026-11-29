// Roc cells as JavaScript calls them (docs/roc.md): one wasm module per
// directory, `roc-cells.wasm`, holding every cell there, whose imports are its
// crash and debug reports and nothing else. A cell's own module names its
// entry. The browser, Deno and the tests load this same file.

/** The first line of a module pronto emitted from a `.roc` source; the rest
 * of the line is the cell's name, its entry in the bundle beside it. */
export const HEADER = "// roc-cell:v2:";

/** The bundle a cell module's directory holds. */
export const BUNDLE = "roc-cells.wasm";

/** What a bundle may import: none of it reaches the world. */
export const IMPORTS = ["env.roc_panic", "env.roc_dbg", "env.roc_expect_failed"];

/** The steps a call may take when its caller names no budget: the property
 * battery's Jessie budget is far smaller; this one only stops a cell that
 * never would. */
export const FUEL = 1e9;

/** The entry a module's header names, or null for a module that is no cell. */
export function cellName(source) {
  if (!source.startsWith(HEADER)) return null;
  const end = source.indexOf("\n");
  return source.slice(HEADER.length, end === -1 ? undefined : end).trim();
}

/**
 * A bundle's cells, by name, from its bytes or its compiled module: each takes a JSON-able value and answers the
 * cell's. A null field is absent, as `??` reads it; Roc's decoder has
 * `Try(_, [Missing])` for that and no null. A `$` key is the sync layer's
 * bookkeeping on a row (`$synced`, `$key`, …), no column of it, and is
 * absent too: a row read as `Dict(Str, Str)` would otherwise not decode. A crash in a cell is thrown here,
 * with its message. One instance serves every cell: each call resets its
 * arena, and nothing calls back into JavaScript mid-call. Every function entry
 * and loop head spends a step of `fuel` (pronto's roc/fuel.ts put the meter
 * in); `spent()` is what the last call took.
 */
export async function rocBundle(bytes, fuel = FUEL) {
  // A host that compiles no code at run time (a Cloudflare Worker) hands
  // over the module it compiled at deploy.
  const module = bytes instanceof WebAssembly.Module ? bytes : await WebAssembly.compile(bytes);
  const reached = WebAssembly.Module.imports(module).map((i) => `${i.module}.${i.name}`).filter((i) => !IMPORTS.includes(i));
  if (reached.length > 0) throw new Error(`a Roc bundle imports ${reached.join(", ")}; it may import only ${IMPORTS.join(", ")}`);
  let memory;
  const text = (ptr, len) => new TextDecoder().decode(new Uint8Array(memory.buffer, ptr, len));
  const instance = await WebAssembly.instantiate(module, {
    env: {
      roc_panic: (ptr, len) => {
        throw new Error(`Roc cell crashed: ${text(ptr, len)}`);
      },
      roc_dbg: (ptr, len) => console.debug(text(ptr, len)),
      roc_expect_failed: (ptr, len) => console.debug(`expect failed: ${text(ptr, len)}`),
    },
  });
  const x = instance.exports;
  memory = x.memory;
  if (!(x.pronto_fuel instanceof WebAssembly.Global)) throw new Error("a Roc bundle carries its fuel meter; build it with pronto's roc.ts");
  const encoder = new TextEncoder();
  let spent = 0;
  const cells = (name) => (input) => {
    const bytes = encoder.encode(`${name}\n${JSON.stringify(input, (k, v) => (v === null || k.startsWith("$") ? undefined : v))}`);
    // A trap unwinds past the epilogue that would restore the stack.
    const stack = x.__stack_pointer.value;
    x.pronto_fuel.value = fuel;
    try {
      // Writing may grow memory, which detaches the old buffer: view it after.
      const at = x.pronto_input(bytes.length);
      new Uint8Array(memory.buffer, at, bytes.length).set(bytes);
      x.pronto_call(bytes.length);
    } catch (err) {
      x.__stack_pointer.value = stack;
      if (x.pronto_fuel.value === 0) throw new RangeError(`Roc fuel limit exceeded (${fuel} steps)`);
      throw err;
    } finally {
      spent = fuel - (x.pronto_fuel.value >>> 0);
    }
    return JSON.parse(text(x.pronto_output_ptr(), x.pronto_output_len()));
  };
  cells.spent = () => spent;
  return cells;
}

/** The cells of the bundle at `url`, fetched and compiled. */
export function loadBundle(url) {
  return fetch(url).then((res) => {
    if (!res.ok) throw new Error(`${res.status} fetching ${url}`);
    return res.arrayBuffer();
  }).then((bytes) => rocBundle(bytes));
}
