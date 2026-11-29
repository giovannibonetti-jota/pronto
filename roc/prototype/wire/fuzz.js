import fc from "npm:fast-check@3.23.2";
import { wire } from "./wire.js";
const bytes = await Deno.readFile(Deno.args[0]);
let memory;
const td = new TextDecoder();
const text = (p, l) => td.decode(new Uint8Array(memory.buffer, p, l));
const { instance } = await WebAssembly.instantiate(bytes, { env: { roc_panic: (p, l) => { throw new Error(text(p, l)); }, roc_dbg: () => {}, roc_expect_failed: () => {} } });
const x = instance.exports; memory = x.memory;
const raw = (b) => { const sp = x.__stack_pointer.value; x.pronto_fuel.value = -1; try { const at = x.pronto_input(b.length); new Uint8Array(memory.buffer, at, b.length).set(b); x.pronto_call(b.length); return JSON.stringify(JSON.parse(text(x.pronto_output_ptr(), x.pronto_output_len()))); } catch (e) { x.__stack_pointer.value = sp; return "CRASH"; } };
const te = new TextEncoder();
const viaJson = (c) => raw(te.encode("delivery_offers\n" + JSON.stringify(c, (k, v) => (v === null || k.startsWith("$") ? undefined : v))));
const viaWire = (c) => raw(wire("offers_wire", c));
const calls = JSON.parse(JSON.parse(await Deno.readTextFile(new URL("./offers-inputs.json", import.meta.url)))).map((s) => JSON.parse(s.slice(s.indexOf("\n") + 1)));
const mutate = (v, next) => typeof v === "string" ? next(v) : Array.isArray(v) ? v.map((e) => mutate(e, next)) : v && typeof v === "object" ? Object.fromEntries(Object.entries(v).map(([k, e]) => [k, mutate(e, next)])) : v;
const run = (label, leafArb, runs) => {
  let crashes = 0, answers = 0, busy = 0;
  fc.assert(fc.property(fc.nat(calls.length - 1), fc.array(leafArb, { minLength: 64, maxLength: 64 }), fc.double({ min: 0, max: 1, noNaN: true }), (i, leaves, rate) => {
    let n = 0;
    // Each string kept or replaced at this run's rate, so some runs keep the places the handler matches on.
    const input = mutate(calls[i], (s) => (n++ * 0.618) % 1 < rate ? leaves[n % leaves.length] : s);
    // Fewer suggestions shown than the answers hold: the handler has updates to make.
    const shown = input.context.rows.place_suggestion ?? [];
    input.context.rows.place_suggestion = shown.slice(0, Math.floor(rate * 4) % (shown.length + 1));
    const a = viaJson(input), b = viaWire(input);
    if (a === "CRASH") crashes++; else { answers++; if (!a.includes("\"updates\":[]")) busy++; }
    if (a !== b) throw new Error(`json ${a.slice(0, 200)}\nwire ${b.slice(0, 200)}`);
  }), { numRuns: runs, seed: 11 });
  console.log(`${label}: ${runs} inputs, same on every one (${answers} answered, ${busy} with updates, ${crashes} refused by both)`);
};
run("strings rewritten", fc.oneof(fc.string(), fc.fullUnicodeString(), fc.constantFrom("", "Rua Augusta, 500", "São Paulo\tSP\t\t\t-23.5\t-46.6", "📦 \"\\", "address", "search", "reverse")), 1000);
run("types broken", fc.oneof(fc.integer(), fc.boolean(), fc.constant([]), fc.constant({})), 200);
