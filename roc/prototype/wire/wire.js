// The writer for Wire.roc: tag byte and body; counts in base-64 digits, so every structural byte is ASCII.
const enc = new TextEncoder();
let buf = new Uint8Array(1 << 16), at = 0;
const room = (n) => { if (at + n > buf.length) { const b = new Uint8Array(Math.max(buf.length * 2, at + n)); b.set(buf); buf = b; } };
const count = (n) => { room(8); while (n >= 64) { buf[at++] = 64 + (n & 63); n = Math.floor(n / 64); } buf[at++] = n; };
const text = (s) => {
  const n = s.length;
  room(n * 3 + 8);
  // Optimistically ASCII: one byte a char, and the count's width known.
  const start = at;
  count(n);
  const body = at;
  let i = 0;
  for (; i < n; i++) { const c = s.charCodeAt(i); if (c > 127) break; buf[at++] = c; }
  if (i === n) return;
  at = start;
  const written = enc.encodeInto(s, buf.subarray(start + 8)).written;
  count(written);
  buf.copyWithin(at, start + 8, start + 8 + written);
  at += written;
  void body;
};
const put = (v) => {
  room(1);
  if (v === null || v === undefined) buf[at++] = 0;
  else if (v === false) buf[at++] = 1;
  else if (v === true) buf[at++] = 2;
  else if (typeof v === "number") { buf[at++] = 3; text(String(v)); }
  else if (typeof v === "string") { buf[at++] = 5; text(v); }
  else if (Array.isArray(v)) { buf[at++] = 6; count(v.length); for (let i = 0; i < v.length; i++) put(v[i]); }
  else {
    buf[at++] = 7;
    let n = 0;
    for (const k in v) if (v[k] !== null && v[k] !== undefined && k[0] !== "$") n++;
    count(n);
    for (const k in v) if (v[k] !== null && v[k] !== undefined && k[0] !== "$") { text(k); put(v[k]); }
  }
};
/** `name`, a newline, and `value` as Wire: a view valid until the next call. */
export function wire(name, value) {
  at = 0;
  room(name.length + 1);
  for (let i = 0; i < name.length; i++) buf[at++] = name.charCodeAt(i);
  buf[at++] = 10;
  put(value);
  return buf.subarray(0, at);
}
