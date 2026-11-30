// Fuel for a Roc bundle: every function entry and loop head spends a step of
// the exported mutable i32 global `pronto_fuel`, and a step taken at zero
// traps. The counter is unsigned: `-1` is the largest budget.

/** The global the meter counts down in. */
export const FUEL = "pronto_fuel";

function leb(n: number): number[] {
  const out: number[] = [];
  do {
    let b = n & 0x7f;
    n >>>= 7;
    if (n !== 0) b |= 0x80;
    out.push(b);
  } while (n !== 0);
  return out;
}

function concat(parts: (Uint8Array | number[])[]): Uint8Array<ArrayBuffer> {
  const out = new Uint8Array(parts.reduce((n, p) => n + p.length, 0));
  let at = 0;
  for (const p of parts) {
    out.set(p, at);
    at += p.length;
  }
  return out;
}

class Reader {
  constructor(readonly b: Uint8Array, public i = 0) {}
  byte(): number {
    if (this.i >= this.b.length) throw new Error("wasm ends mid-instruction");
    return this.b[this.i++];
  }
  u32(): number {
    let r = 0, s = 0, x;
    do {
      x = this.byte();
      r |= (x & 0x7f) << s;
      s += 7;
    } while (x & 0x80);
    return r >>> 0;
  }
  skipLeb() {
    while (this.byte() & 0x80);
  }
  blockType() {
    const t = this.b[this.i];
    if (t === 0x40 || (t >= 0x6f && t <= 0x7f)) this.i++;
    else this.skipLeb();
  }
}

/** Offsets in a body, after which a step is spent: each loop's block type. */
function loopHeads(r: Reader, end: number): number[] {
  const heads: number[] = [];
  while (r.i < end) {
    const op = r.byte();
    if (op === 0x02 || op === 0x04) r.blockType();
    else if (op === 0x03) {
      r.blockType();
      heads.push(r.i);
    } else if (op === 0x0c || op === 0x0d || op === 0x10 || op === 0x12 || (op >= 0x20 && op <= 0x26) || op === 0xd2) r.skipLeb();
    else if (op === 0x0e) {
      for (let n = r.u32() + 1; n > 0; n--) r.skipLeb();
    } else if (op === 0x11 || op === 0x13) {
      r.skipLeb();
      r.skipLeb();
    } else if (op === 0x1c) {
      for (let n = r.u32(); n > 0; n--) r.byte();
    } else if (op >= 0x28 && op <= 0x3e) {
      r.skipLeb();
      r.skipLeb();
    } else if (op === 0x3f || op === 0x40 || op === 0x41 || op === 0x42) r.skipLeb();
    else if (op === 0x43) r.i += 4;
    else if (op === 0x44) r.i += 8;
    else if (op === 0xd0) r.byte();
    else if (op === 0xfc) {
      const sub = r.u32();
      if (sub <= 7) continue;
      const imms = [0, 0, 0, 0, 0, 0, 0, 0, 2, 1, 2, 1, 2, 1, 2, 1, 1, 1][sub];
      if (imms === undefined) throw new Error(`wasm opcode 0xfc ${sub} is not one the fuel meter knows`);
      for (let n = imms; n > 0; n--) r.skipLeb();
    } else if (op === 0xfd) {
      const sub = r.u32();
      if (sub <= 0x0b || sub === 0x5c || sub === 0x5d) {
        r.skipLeb();
        r.skipLeb();
      } else if (sub === 0x0c || sub === 0x0d) r.i += 16;
      else if (sub >= 0x15 && sub <= 0x22) r.byte();
      else if (sub >= 0x54 && sub <= 0x5b) {
        r.skipLeb();
        r.skipLeb();
        r.byte();
      } else if (sub > 0x113) throw new Error(`wasm opcode 0xfd ${sub} is not one the fuel meter knows`);
    } else if (op > 0xc4 && op !== 0xd1) throw new Error(`wasm opcode 0x${op.toString(16)} is not one the fuel meter knows`);
  }
  return heads;
}

/** The bundle with its meter in: a step's cost is the same on every engine. */
export function meter(wasm: Uint8Array): Uint8Array<ArrayBuffer> {
  const sections: { id: number; body: Uint8Array }[] = [];
  const r = new Reader(wasm, 8);
  while (r.i < wasm.length) {
    const id = r.byte();
    const size = r.u32();
    sections.push({ id, body: wasm.subarray(r.i, r.i + size) });
    r.i += size;
  }
  const section = (id: number) => sections.find((s) => s.id === id);
  if (section(7) === undefined || section(10) === undefined) throw new Error("a Roc bundle has exports and code");

  let importedGlobals = 0;
  const imports = section(2);
  if (imports !== undefined) {
    const ir = new Reader(imports.body);
    for (let n = ir.u32(); n > 0; n--) {
      for (let k = 0; k < 2; k++) {
        const len = ir.u32();
        ir.i += len;
      }
      const kind = ir.byte();
      if (kind === 0) ir.skipLeb();
      else if (kind === 1) {
        ir.byte();
        const flags = ir.byte();
        ir.skipLeb();
        if (flags & 1) ir.skipLeb();
      } else if (kind === 2) {
        const flags = ir.byte();
        ir.skipLeb();
        if (flags & 1) ir.skipLeb();
      } else {
        importedGlobals++;
        ir.i += 2;
      }
    }
  }
  const globals = section(6) ?? { id: 6, body: new Uint8Array([0]) };
  if (section(6) === undefined) sections.splice(sections.findIndex((s) => s.id > 6), 0, globals);
  const gr = new Reader(globals.body);
  const own = gr.u32();
  const g = leb(importedGlobals + own);
  globals.body = concat([leb(own + 1), globals.body.subarray(gr.i), [0x7f, 0x01, 0x41, 0x00, 0x0b]]);

  const exports = section(7)!;
  const er = new Reader(exports.body);
  const name = new TextEncoder().encode(FUEL);
  exports.body = concat([leb(er.u32() + 1), exports.body.subarray(er.i), leb(name.length), name, [0x03, ...g]]);

  // global.get g; i32.eqz; if; unreachable; end; global.set g (global.get g - 1)
  const step = [0x23, ...g, 0x45, 0x04, 0x40, 0x00, 0x0b, 0x23, ...g, 0x41, 0x01, 0x6b, 0x24, ...g];
  const code = section(10)!;
  const cr = new Reader(code.body);
  const bodies: (Uint8Array | number[])[] = [leb(cr.u32())];
  while (cr.i < code.body.length) {
    const size = cr.u32();
    const end = cr.i + size;
    const start = cr.i;
    for (let n = cr.u32(); n > 0; n--) {
      cr.skipLeb();
      cr.byte();
    }
    const at = [cr.i, ...loopHeads(cr, end)];
    if (cr.i !== end) throw new Error("a function body ends mid-instruction");
    const parts: (Uint8Array | number[])[] = [];
    let from = start;
    for (const cut of at) {
      parts.push(code.body.subarray(from, cut), step);
      from = cut;
    }
    parts.push(code.body.subarray(from, end));
    const body = concat(parts);
    bodies.push(leb(body.length), body);
  }
  code.body = concat(bodies);

  return concat([wasm.subarray(0, 8), ...sections.flatMap((s) => [[s.id, ...leb(s.body.length)], s.body])]);
}

/** `wasm` with a custom section `name` holding `text` appended. */
export function withCustom(wasm: Uint8Array, name: string, text: string): Uint8Array<ArrayBuffer> {
  const n = new TextEncoder().encode(name), t = new TextEncoder().encode(text);
  return concat([wasm, [0, ...leb(leb(n.length).length + n.length + t.length)], leb(n.length), n, t]);
}
