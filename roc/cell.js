// A Roc cell as JavaScript calls it (docs/roc.md): one wasm module whose
// imports are its crash and debug reports and nothing else, called with JSON.
// The browser, Deno and the tests load this same file.

/** The first line of a module pronto emitted from a `.roc` source. */
export const HEADER = "// roc-cell:v1:";

/** What a cell may import: none of it reaches the world. */
export const IMPORTS = ["env.roc_panic", "env.roc_dbg", "env.roc_expect_failed"];

/** The wasm a module's header carries, or null for a module that is no cell. */
export function cellBytes(source) {
  if (!source.startsWith(HEADER)) return null;
  const end = source.indexOf("\n");
  const raw = atob(source.slice(HEADER.length, end === -1 ? undefined : end).trim());
  return Uint8Array.from(raw, (c) => c.charCodeAt(0));
}

/**
 * The cell's function: a JSON-able value in, the cell's answer out. A null
 * field is absent, as `??` reads it; Roc's decoder has `Try(_, [Missing])`
 * for that and no null. A crash in the cell is thrown here, with its message.
 */
export async function rocCell(bytes) {
  const module = await WebAssembly.compile(bytes);
  const reached = WebAssembly.Module.imports(module).map((i) => `${i.module}.${i.name}`).filter((i) => !IMPORTS.includes(i));
  if (reached.length > 0) throw new Error(`a Roc cell imports ${reached.join(", ")}; it may import only ${IMPORTS.join(", ")}`);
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
  return (input) => {
    const bytes = new TextEncoder().encode(JSON.stringify(input, (_, v) => (v === null ? undefined : v)));
    // Writing may grow memory, which detaches the old buffer: view it after.
    const at = x.pronto_input(bytes.length);
    new Uint8Array(memory.buffer, at, bytes.length).set(bytes);
    x.pronto_call(bytes.length);
    return JSON.parse(text(x.pronto_output_ptr(), x.pronto_output_len()));
  };
}
