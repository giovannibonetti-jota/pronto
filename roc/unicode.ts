// Writes roc/platform/Unicode.roc: the Unicode data Text.roc needs to read
// text as JavaScript does, taken from the engine that runs this script, so a
// cell folds and lowercases as the Jessie it replaces did under that engine.
//
//   deno run --allow-write roc/unicode.ts
//
// Rerun it when Deno's Unicode version moves (the module's header names it).

const ALL = function* () {
  for (let c = 0; c <= 0x10ffff; c++) if (c < 0xd800 || c > 0xdfff) yield c;
};
const HANGUL = [0xac00, 0xd7a3];
const isMark = /^\p{M}$/u;

function ranges(test: (ch: string) => boolean): number[] {
  const out: number[] = [];
  let start = -1;
  for (let c = 0; c <= 0x110000; c++) {
    const ok = c < 0x110000 && !(c >= 0xd800 && c <= 0xdfff) && test(String.fromCodePoint(c));
    if (ok && start < 0) start = c;
    if (!ok && start >= 0) {
      out.push(start, c - 1);
      start = -1;
    }
  }
  return out;
}

/** A map of code points to strings as two sorted lists, and the few longer
 * than one code point beside them. */
function table(map: (ch: string) => string | null) {
  const keys: number[] = [], values: number[] = [], longKeys: number[] = [], longValues: number[][] = [];
  for (const c of ALL()) {
    const to = map(String.fromCodePoint(c));
    if (to === null) continue;
    const cps = [...to].map((s) => s.codePointAt(0)!);
    if (cps.length === 1) {
      keys.push(c);
      values.push(cps[0]);
    } else {
      longKeys.push(c);
      longValues.push(cps);
    }
  }
  return { keys, values, longKeys, longValues };
}

// NFD then dropping \p{M}, one code point at a time: a mark is dropped whole,
// and Hangul syllables are decomposed by their algorithm in Text.roc.
const fold = table((ch) => {
  const c = ch.codePointAt(0)!;
  if (isMark.test(ch) || (c >= HANGUL[0] && c <= HANGUL[1])) return null;
  const s = ch.normalize("NFD").replace(/\p{M}/gu, "");
  return s === ch ? null : s;
});
const lower = table((ch) => (ch.toLowerCase() === ch ? null : ch.toLowerCase()));

const list = (name: string, xs: number[]) => {
  const rows: string[] = [];
  for (let i = 0; i < xs.length; i += 16) rows.push(`        ${xs.slice(i, i + 16).join(", ")},`);
  return `    ${name} : List(U32)\n    ${name} = [\n${rows.join("\n")}\n    ]\n`;
};
const longs = (name: string, keys: number[], values: number[][]) =>
  `    ${name} : List({ from : U32, to : List(U32) })\n    ${name} = [${keys.map((k, i) => `{ from: ${k}, to: [${values[i].join(", ")}] }`).join(", ")}]\n`;

const version = (Deno.version as { v8: string }).v8;
const unicode = (globalThis as unknown as { process: { versions: { unicode: string } } }).process.versions.unicode;
const source = `# Emitted by pronto's roc/unicode.ts from V8 ${version}, Unicode ${unicode}; do not edit.
# Sorted code points and what they map to (docs/roc.md#text).
Unicode := [].{
${list("marks", ranges((ch) => isMark.test(ch)))}
${list("fold_from", fold.keys)}
${list("fold_to", fold.values)}
${longs("fold_long", fold.longKeys, fold.longValues)}
${list("lower_from", lower.keys)}
${list("lower_to", lower.values)}
${longs("lower_long", lower.longKeys, lower.longValues)}
${list("cased", ranges((ch) => /^\p{Cased}$/u.test(ch)))}
${list("case_ignorable", ranges((ch) => /^\p{Case_Ignorable}$/u.test(ch)))}
${list("spaces", ranges((ch) => /^\s$/u.test(ch)))}
}
`;
await Deno.writeTextFile(new URL("./platform/Unicode.roc", import.meta.url), source);
