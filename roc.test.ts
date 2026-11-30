import { assert, assertEquals, assertRejects, assertStringIncludes, assertThrows } from "@std/assert";
import { rocCells } from "./roc.ts";
import { BUNDLE, cellName, rocBundle } from "./roc/cell.js";
import { jessieFacts } from "./jessie.ts";

// Snapcards' count-step, as Jessie: the expectations below are its answers,
// not the cell's.
const jessie = ({ context, event }: any, params: any) => {
  const held = Number(context.items[0]?.card_count ?? 5);
  const typed = String(event.value ?? "").trim();
  const asked = params.delta === 0 ? (typed === "" ? NaN : Number(typed)) : held + params.delta;
  return Number.isFinite(asked) ? Math.min(20, Math.max(1, Math.round(asked))) : held;
};

const COUNT_STEP = `app [handle] { pf: platform "./platform/main.roc" }

import pf.Pronto

Input : {
    context : { items : List({ card_count : Try(I64, [Missing]) }) },
    event : { value : Try(Str, [Missing]) },
    params : { delta : I64 },
}

count_step : Input -> I64
count_step = |{ context, event, params }| {
    held = match List.first(context.items) {
        Ok({ card_count: Ok(n) }) => n
        _ => 5
    }
    asked = if params.delta == 0 {
        match event.value {
            Ok(text) => typed(text)
            Err(Missing) => Err(Missing)
        }
    } else {
        Ok(held + params.delta)
    }
    match asked {
        Ok(n) => n.max(1).min(20)
        Err(_) => held
    }
}

typed : Str -> Try(I64, [BadNumStr, OutOfRange])
typed = |text| Dec.round_to_i64_try(Dec.from_str(Str.trim(text))?)

handle = Pronto.pure(count_step)

expect count_step({ context: { items: [] }, event: { value: Err(Missing) }, params: { delta: 1 } }) == 6
`;

/** A cell as a terminal loads it: its name from its module, run in the bundle beside it. */
const DOUBLE = `app [handle] { pf: platform "./platform/main.roc" }

import pf.Pronto

double : { n : I64 } -> { doubled : I64 }
double = |{ n }| { doubled: n * 2 }

handle = Pronto.pure(double)
`;

async function load(dir: string, rel: string) {
  const stub = await Deno.readTextFile(`${dir}/${rel}`);
  const bundle = await rocBundle(await Deno.readFile(`${dir}/${rel.slice(0, rel.lastIndexOf("/"))}/${BUNDLE}`));
  return { stub, cell: bundle(cellName(stub)!) };
}

async function app(files: Record<string, string>): Promise<string> {
  const dir = await Deno.makeTempDir();
  await Deno.mkdir(`${dir}/shell/handlers`, { recursive: true });
  for (const [name, text] of Object.entries(files)) await Deno.writeTextFile(`${dir}/shell/handlers/${name}`, text);
  return dir;
}

Deno.test("a Roc handler answers as the Jessie it replaces, through its emitted module", async () => {
  const dir = await app({ "count-step.roc": COUNT_STEP });
  assertEquals(await rocCells(dir), ["shell/handlers/count-step.js"]);
  const { stub, cell } = await load(dir, "shell/handlers/count-step.js");
  for (
    const [context, event, params] of [
      [{ items: [{ card_count: 20 }] }, {}, { delta: 1 }],
      [{ items: [{ card_count: 1 }] }, {}, { delta: -1 }],
      [{ items: [] }, {}, { delta: -1 }],
      [{ items: [{ card_count: 7 }] }, { value: " 4.6 " }, { delta: 0 }],
      [{ items: [{ card_count: 7 }] }, { value: "-3" }, { delta: 0 }],
      [{ items: [{ card_count: 7 }] }, { value: "abc" }, { delta: 0 }],
      [{ items: [{ card_count: 9 }] }, { value: null }, { delta: 0 }],
      [{ items: [{ card_count: 9 }] }, { value: "  " }, { delta: 0 }],
    ]
  ) {
    assertEquals(cell({ context, event, params }), jessie({ context, event }, params), JSON.stringify({ context, event, params }));
  }
  // The body is a handler a terminal without cells loads and refuses to run.
  assertEquals(jessieFacts(stub, "handler"), { references: [], completion: "arrow" });
  const body = stub.split("\n").slice(2).join("\n");
  assertStringIncludes(String(await Promise.resolve().then(() => (0, eval)(body)({ context: {}, event: {} }, {})).catch((e) => e)), "is a Roc cell");
});

Deno.test("a cell whose input does not decode crashes, naming the field", async () => {
  const dir = await app({ "count-step.roc": COUNT_STEP });
  await rocCells(dir);
  const { cell } = await load(dir, "shell/handlers/count-step.js");
  let error = "";
  try {
    cell({ context: { items: [] }, event: {} });
  } catch (e) {
    error = String(e);
  }
  assertStringIncludes(error, "params");
});

Deno.test("a program roc would still build is refused when it does not check or its expects fail", async () => {
  // roc build writes a module for both, which crashes or lies when called.
  const typo = await app({ "count-step.roc": COUNT_STEP.replace("n.max(1)", "n.clamp(1)") });
  await assertRejects(() => rocCells(typo), Error, "clamp");
  const wrong = await app({ "count-step.roc": COUNT_STEP.replace("== 6", "== 7") });
  await assertRejects(() => rocCells(wrong), Error, "roc test");
});

Deno.test("one bundle serves every cell in a directory, each by its own name", async () => {
  const dir = await app({ "count-step.roc": COUNT_STEP, "double.roc": DOUBLE });
  assertEquals(await rocCells(dir), ["shell/handlers/count-step.js", "shell/handlers/double.js"]);
  const step = (await load(dir, "shell/handlers/count-step.js")).cell;
  const double = (await load(dir, "shell/handlers/double.js")).cell;
  // Interleaved: the shared instance's arena keeps no call's answer for the next.
  assertEquals([double({ n: 21 }), step({ context: { items: [] }, event: {}, params: { delta: 1 } }), double({ n: -4 })], [{ doubled: 42 }, 6, { doubled: -8 }]);
  await Deno.remove(`${dir}/shell/handlers/double.roc`);
  await Deno.remove(`${dir}/shell/handlers/double.js`);
  await rocCells(dir);
  const leftover = await rocBundle(await Deno.readFile(`${dir}/shell/handlers/${BUNDLE}`));
  assertThrows(() => leftover("double")({ n: 1 }), Error, "no Roc cell named double");
});

Deno.test("a handler is Roc or Jessie, and a cell outlives no source", async () => {
  const both = await app({ "count-step.roc": COUNT_STEP, "count-step.js": "({ context }) => 1;\n" });
  await assertRejects(() => rocCells(both), Error, "written twice");
  const dir = await app({ "count-step.roc": COUNT_STEP });
  await rocCells(dir);
  await Deno.remove(`${dir}/shell/handlers/count-step.roc`);
  await assertRejects(() => rocCells(dir), Error, "which is gone");
});

const LONG_ARTICLES = `app [handle] { pf: platform "./platform/main.roc" }

import pf.Pronto

Inputs : { article : List({ id : Str, words : U64 }) }

plan : Inputs, U64, List(Str) -> List({ wasm : Str, input : Str })
plan = |{ article }, _seed, outputs| if List.is_empty(outputs) { article.map(|a| { wasm: "count", input: a.id }) } else { [] }

finish : Inputs, List(Str) -> { long : List(Str), words : U64 }
finish = |{ article }, _outputs| { long: article.keep_if(|a| a.words > 100).map(|a| a.id), words: article.fold(0, |sum, a| sum + a.words) }

queries : Dict(Str, Str)
queries = Dict.empty()

handle = Pronto.computation({ reads: ["article"], queries, plan, finish })
`;

Deno.test("a Roc computation answers declare, plan and finish, and its module refuses an import", async () => {
  const dir = await Deno.makeTempDir();
  await Deno.mkdir(`${dir}/computations`);
  await Deno.writeTextFile(`${dir}/computations/long-articles.roc`, LONG_ARTICLES);
  assertEquals(await rocCells(dir), ["computations/long-articles.js"]);
  const { cell } = await load(dir, "computations/long-articles.js");
  const inputs = { article: [{ id: "a", words: 150 }, { id: "b", words: 20 }] };
  assertEquals(cell({ op: "declare" }), { reads: ["article"], queries: {} });
  assertEquals(cell({ op: "plan", inputs, seed: 7, outputs: [] }), [{ wasm: "count", input: "a" }, { wasm: "count", input: "b" }]);
  assertEquals(cell({ op: "plan", inputs, seed: 7, outputs: ["1", "2"] }), []);
  assertEquals(cell({ op: "finish", inputs, outputs: ["1", "2"] }), { long: ["a"], words: 170 });
  await assertRejects(() => import(`file://${dir}/computations/long-articles.js`), Error, "is a Roc cell");
});

const SPIN = `app [handle] { pf: platform "./platform/main.roc" }

import pf.Pronto

spin : I64, I64 -> I64
spin = |n, steps| if n == 0 { steps } else { spin(n + 1, steps + 1) }

count : { n : I64 } -> I64
count = |{ n }| spin(n, 0)

handle = Pronto.pure(count)
`;

Deno.test("a cell that never finishes is stopped by its fuel, and the bundle serves the next call", async () => {
  const dir = await app({ "spin.roc": SPIN, "double.roc": DOUBLE });
  await rocCells(dir);
  const cells = await rocBundle(await Deno.readFile(`${dir}/shell/handlers/${BUNDLE}`), 200_000);
  // Counting up from -n reaches zero after n steps; from 1 it never does.
  assertEquals(cells("spin")({ n: -1000 }), 1000);
  const small = cells.spent();
  assertEquals(cells("spin")({ n: -1000 }), 1000);
  assertEquals(cells.spent(), small, "the same input costs the same fuel");
  cells("spin")({ n: -2000 });
  // More turns cost more; how many steps a turn is depends on what --opt unrolled.
  assertEquals(cells.spent() > small, true, `a loop's turns are steps: ${small} then ${cells.spent()}`);
  assertThrows(() => cells("spin")({ n: 1 }), RangeError, "Roc fuel limit exceeded (200000 steps)");
  assertEquals(cells.spent(), 200_000);
  for (let i = 0; i < 3; i++) assertThrows(() => cells("spin")({ n: 1 }), RangeError, "fuel");
  assertEquals(cells("double")({ n: 21 }), { doubled: 42 });
});

const COLUMNS = `app [handle] { pf: platform "./platform/main.roc" }

import pf.Pronto

columns : { rows : List(Dict(Str, Str)) } -> List(Str)
columns = |{ rows }| rows.map(|row| Str.join_with(Dict.keys(row), ","))

handle = Pronto.pure(columns)
`;

Deno.test("a row read as a dictionary decodes without the sync layer's bookkeeping", async () => {
  const dir = await app({ "columns.roc": COLUMNS });
  await rocCells(dir);
  const { cell } = await load(dir, "shell/handlers/columns.js");
  // The shape a synced TanStack DB row reaches a handler in.
  const row = { id: "a", label: "Av. Paulista", $synced: true, $origin: "remote", $key: "a", $collectionId: "place_suggestion", region: null };
  assertEquals(cell({ rows: [row] }), ["id,label"]);
});

const TYPED = `app [handle] { pf: platform "./platform/main.roc" }

import pf.Pronto
import Rows

label : { rows : List(Rows.PlaceSuggestion) } -> List(Str)
label = |{ rows }| rows.map(|r| match r.district { Ok(d) => "\${r.city} (\${d}) \${r.rank.to_str()}", Err(Missing) => r.city })

handle = Pronto.pure(label)
`;

Deno.test("a cell names an entity's row by the schema's columns", async () => {
  const dir = await app({ "label.roc": TYPED });
  await Deno.writeTextFile(`${dir}/shell/shell.json`, JSON.stringify({ schema: { place_suggestion: { fields: [
    { name: "city", type: "string", required: true },
    { name: "rank", type: "int32", required: true },
    { name: "district", type: "string" },
    { name: "extra", type: "jsonb", required: true },
  ] } } }));
  await rocCells(dir);
  const { cell } = await load(dir, "shell/handlers/label.js");
  // A column of a type Roc does not decode is left out, and ignored in the row.
  assertEquals(cell({ rows: [{ city: "São Paulo", rank: 2, district: "Sé", extra: { a: 1 } }, { city: "Recife", rank: 1, extra: [] }] }), ["São Paulo (Sé) 2", "Recife"]);
});

const ECHO = `app [handle] { pf: platform "./platform/main.roc" }

import pf.Pronto

echo : { items : List(Str), note : Try(Str, [Missing]) } -> { items : List(Str), note : Try(Str, [Missing]), first : Try(Str, [Missing]) }
echo = |{ items, note }| { items, note, first: List.first(items).map_err(|_| Missing) }

handle = Pronto.pure(echo)
`;

// Regression: a record's derived encoder announces every field but writes none
// that is Err(Missing), so an answer with one desynced the reader.
Deno.test("an answer crosses in Wire whole: absent fields, long lists and any text", async () => {
  const dir = await app({ "echo.roc": ECHO });
  await rocCells(dir);
  const { cell } = await load(dir, "shell/handlers/echo.js");
  const items = Array.from({ length: 4100 }, (_, i) => `${i}·${"ação 🎴".repeat(i % 7)}`);
  assertEquals(cell({ items, note: null }), { items, first: items[0] });
  assertEquals(cell({ items: [], note: "x".repeat(70) }), { items: [], note: "x".repeat(70) });
});

const SHAPES = `app [handle] { pf: platform "./platform/main.roc" }

import pf.Pronto
import pf.Text
import pf.Value

shapes : Value -> Value
shapes = |input| match Value.field(input, "text") {
    Ok(Text(s)) => Fields([
        { key: "fold", value: Text(Text.fold(s)) },
        { key: "lower", value: Text(Text.lower(s)) },
        { key: "trim", value: Text(Text.trim(s)) },
        { key: "slice", value: Text(Text.slice(s, 5)) },
        { key: "units", value: Num(Text.units(s).to_str()) },
        { key: "before", value: Bool(Value.field(input, "other").map_ok(|o| match o { Text(t) => Text.compare(s, t) == Before, _ => Bool.False }).ok_or(Bool.False)) },
    ])
    _ => Value.set(input, "seen", Bool(Value.contains(input, "region")))
}

handle = Pronto.pure(shapes)
`;

Deno.test("a cell of any shape sees null fields and $ keys where they stood, and reads text as JavaScript does", async () => {
  const dir = await app({ "shapes.roc": SHAPES });
  await rocCells(dir);
  const { cell } = await load(dir, "shell/handlers/shapes.js");
  // A record drops these; a Value keeps them in place, as `in` and a spread see them.
  const row = { id: "a", $synced: true, region: null, label: "Sé", $key: "a", n: 1.5 };
  assertEquals(JSON.stringify(cell(row)), JSON.stringify({ ...row, seen: true }));
  // Final sigma, Hangul, an astral code point and a cut through one.
  const text = "\u00a0ΣΑΣ Ação 한글 🎴x\u2028";
  assertEquals(cell({ text }), {
    fold: text.normalize("NFD").replace(/\p{M}/gu, ""),
    lower: text.toLowerCase(),
    trim: text.trim(),
    slice: "\u00a0ΣΑΣ ",
    units: text.length,
    before: false,
  });
  assertEquals((cell({ text: "🎴🎴🎴" }) as { slice: string }).slice, "🎴🎴\ufffd");
  // UTF-16 puts an astral code point's surrogates below U+E000, where UTF-8's
  // byte order puts it above; plain ASCII still compares by its bytes.
  for (const [text, other] of [["🎴", "\ue000"], ["\uffff", "🎴"], ["ab", "abc"], ["b", "a"], ["Z", "a"]]) {
    assertEquals((cell({ text, other }) as { before: boolean }).before, text < other, `${text} < ${other}`);
  }
});

// docs/roc-language quotes roc/idioms: each claim it makes is an expect there.
Deno.test("the language notes for cell authors still check and their expects hold", async () => {
  const files: Record<string, string> = {};
  for await (const e of Deno.readDir(new URL("./roc/idioms/", import.meta.url))) {
    files[e.name] = await Deno.readTextFile(new URL(`./roc/idioms/${e.name}`, import.meta.url));
  }
  const dir = await app(files);
  await rocCells(dir);
  const { cell } = await load(dir, "shell/handlers/cells.js");
  const rows = { card: [{ id: "a", deck: "d", front: "x" }, { id: "b", deck: "e", front: "y" }] };
  assertEquals(cell({ context: { rows }, event: { type: "click" }, params: { deck_id: "d" } }), {
    updates: [{ op: "put", entity: "tally", id: "d", row: { kind: "click", cards: 1, first: "x" } }],
  });
  assertEquals(cell({ context: {}, params: { deck_id: "d" } }), { updates: [] });
});

Deno.test("a bundle is rebuilt only when what it was built from changes", async () => {
  const dir = await app({ "double.roc": DOUBLE });
  await rocCells(dir);
  const built = await Deno.stat(`${dir}/shell/handlers/${BUNDLE}`);
  await rocCells(dir);
  assertEquals((await Deno.stat(`${dir}/shell/handlers/${BUNDLE}`)).mtime, built.mtime);
  await Deno.writeTextFile(`${dir}/shell/handlers/double.roc`, DOUBLE.replace("n * 2", "n * 3"));
  await rocCells(dir);
  assertEquals((await load(dir, "shell/handlers/double.js")).cell({ n: 5 }), { doubled: 15 });
  // A size build is a different bundle: switching rebuilds it, both ways.
  Deno.env.set("PRONTO_ROC_OPT", "size");
  try {
    await rocCells(dir);
  } finally {
    Deno.env.delete("PRONTO_ROC_OPT");
  }
  const small = await Deno.readFile(`${dir}/shell/handlers/${BUNDLE}`);
  assertEquals((await load(dir, "shell/handlers/double.js")).cell({ n: 5 }), { doubled: 15 });
  await rocCells(dir);
  const fast = await Deno.readFile(`${dir}/shell/handlers/${BUNDLE}`);
  assert(fast.length !== small.length || fast.some((b, i) => b !== small[i]));
});
