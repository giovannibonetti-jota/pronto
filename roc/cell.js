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

// Wire (roc/platform/Wire.roc): a tag byte and its body. 0 null, 1 false,
// 2 true, 3 number (its text), 5 string, 6 list (count, items), 7 object
// (count, then each key's text and value), 8 object with hidden fields
// (their count, each one's position, key and value, then a 7's body). A text is its UTF-8 length and
// bytes; a count is base-64 digits, least significant first, 64 + d
// continuing. Every structural byte is ASCII, so the bytes stay a Str.
const utf8 = new TextEncoder();
const fromUtf8 = new TextDecoder();
let buf = new Uint8Array(1 << 16), at = 0;
const room = (n) => {
  if (at + n <= buf.length) return;
  const grown = new Uint8Array(Math.max(buf.length * 2, at + n));
  grown.set(buf);
  buf = grown;
};
const putCount = (n) => {
  room(8);
  while (n >= 64) {
    buf[at++] = 64 + (n % 64);
    n = Math.floor(n / 64);
  }
  buf[at++] = n;
};
const putText = (s) => {
  const n = s.length;
  room(n * 3 + 16);
  const start = at;
  putCount(n);
  let i = 0;
  for (; i < n; i++) {
    const c = s.charCodeAt(i);
    if (c > 127) break;
    buf[at++] = c;
  }
  if (i === n) return;
  // Not ASCII: its length in bytes is only known once it is written.
  const written = utf8.encodeInto(s, buf.subarray(start + 8)).written;
  at = start;
  putCount(written);
  buf.copyWithin(at, start + 8, start + 8 + written);
  at += written;
};
// What JSON.stringify keeps: an unencodable field is absent and an
// unencodable item null, and so is a NaN or an infinity. A null field and a
// `$` key (the sync layer's bookkeeping on a row: `$synced`, `$key`, …) cross
// hidden, under tag 8: a Value reads them where they stood, and a record or a
// dict finds them absent.
const dropped = (v) => v === undefined || typeof v === "function" || typeof v === "symbol";
const json = (v) => (v !== null && typeof v === "object" && typeof v.toJSON === "function" ? v.toJSON() : v);
const isNull = (v) => v === null || (typeof v === "number" && !Number.isFinite(v));
const hidden = ([k, v]) => k[0] === "$" || isNull(v);
const put = (v) => {
  v = json(v);
  room(1);
  if (dropped(v) || isNull(v)) buf[at++] = 0;
  else if (v === false) buf[at++] = 1;
  else if (v === true) buf[at++] = 2;
  else if (typeof v === "number") {
    buf[at++] = 3;
    putText(String(v));
  } else if (typeof v === "string") {
    buf[at++] = 5;
    putText(v);
  } else if (Array.isArray(v)) {
    buf[at++] = 6;
    putCount(v.length);
    for (let i = 0; i < v.length; i++) put(v[i]);
  } else {
    const fields = [];
    for (const k of Object.keys(v)) {
      const field = json(v[k]);
      if (!dropped(field)) fields.push([k, field]);
    }
    const shown = fields.filter((f) => !hidden(f));
    if (shown.length < fields.length) {
      buf[at++] = 8;
      putCount(fields.length - shown.length);
      fields.forEach((f, i) => {
        if (!hidden(f)) return;
        putCount(i);
        putText(f[0]);
        put(f[1]);
      });
    } else {
      buf[at++] = 7;
    }
    putCount(shown.length);
    for (const [k, f] of shown) {
      putText(k);
      put(f);
    }
  }
};
/** A call's bytes: the cell's name, a newline, and its input in Wire. A view
 * valid until the next call. */
export function wireCall(name, input) {
  at = 0;
  room(name.length * 3 + 1);
  at += utf8.encodeInto(name, buf.subarray(0)).written;
  buf[at++] = 10;
  put(input);
  return buf.subarray(0, at);
}

/** The value Wire `bytes` hold, as JSON.parse reads the JSON of it. */
export function readWire(bytes) {
  let i = 0;
  const count = () => {
    let n = 0, scale = 1;
    for (;;) {
      const d = bytes[i++];
      if (d === undefined) throw new Error("Wire ends early");
      if (d < 64) return n + d * scale;
      n += (d - 64) * scale;
      scale *= 64;
    }
  };
  const text = () => {
    const n = count();
    const end = i + n;
    if (end > bytes.length) throw new Error("Wire ends early");
    if (n < 32) {
      let s = "";
      for (let j = i; j < end; j++) {
        const c = bytes[j];
        if (c > 127) {
          s = fromUtf8.decode(bytes.subarray(i, end));
          break;
        }
        s += String.fromCharCode(c);
      }
      i = end;
      return s;
    }
    const s = fromUtf8.decode(bytes.subarray(i, end));
    i = end;
    return s;
  };
  const value = () => {
    const tag = bytes[i++];
    switch (tag) {
      case 0: return null;
      case 1: return false;
      case 2: return true;
      case 3: return Number(text());
      case 5: return text();
      case 6: {
        const n = count();
        const list = new Array(n);
        for (let j = 0; j < n; j++) list[j] = value();
        return list;
      }
      case 7: {
        const n = count();
        const object = {};
        for (let j = 0; j < n; j++) {
          const k = text();
          // JSON.parse makes `__proto__` a field, not the prototype.
          if (k === "__proto__") Object.defineProperty(object, k, { value: value(), enumerable: true, writable: true, configurable: true });
          else object[k] = value();
        }
        return object;
      }
      default: throw new Error(`Wire has no tag ${tag}`);
    }
  };
  const result = value();
  if (i !== bytes.length) throw new Error("Wire has bytes after its value");
  return result;
}

/**
 * A bundle's cells, by name, from its bytes or its compiled module: each takes
 * a JSON-able value and answers the cell's, both crossing in Wire. A null field is absent, as `??` reads it; Roc's decoder has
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
  let spent = 0;
  const cells = (name) => (input) => {
    const bytes = wireCall(name, input);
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
    return readWire(new Uint8Array(memory.buffer, x.pronto_output_ptr(), x.pronto_output_len()));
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
