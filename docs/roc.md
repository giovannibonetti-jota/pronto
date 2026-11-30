# Roc cells

A pure module can be written in [Roc](https://www.roc-lang.org) 0.1 instead of Jessie. Roc's compiler checks the purity, exhaustiveness and types that the Jessie scan only approximates. Deno still hosts everything: a Roc module is compiled to WebAssembly, and that module can reach nothing.

## What an author writes

`shell/handlers/<name>.roc` for a handler or a validation, and `computations/<name>.roc` for a computation. The file is a Roc app on the platform pronto copies next to it:

```roc
app [handle] { pf: platform "./platform/main.roc" }

import pf.Pronto

count_step : { context : { items : List({ card_count : Try(I64, [Missing]) }) }, event : { value : Try(Str, [Missing]) }, params : { delta : I64 } } -> I64
count_step = |{ context, event, params }| ...

handle = Pronto.pure(count_step)

expect count_step(...) == 6
```

`Pronto.pure(f)` reads the call's input, `{ context, event, params }`, from [Wire](#wire) into the type `f` takes, and writes `f`'s answer back in Wire. A field that is absent or `null` decodes as `Err(Missing)` when its type is `Try(_, [Missing])`. A record or a dict does not see keys starting with `$`: they are the sync layer's bookkeeping on a row (`$synced`, `$key`, and so on), not columns, and a row read as `Dict(Str, Str)` could not decode them. A cell that reads a value of any shape takes a [Value](#value), which sees them. Any other mismatch crashes: a missing field is named, and a value of the wrong type is named by the type expected (`expected a string`), not by its field. `shell/handlers/Rows.roc` gives a record per entity of the schema, as the last generation wrote it to `shell/shell.json`: a cell writes `List(Rows.DeliveryDraft)` instead of restating the columns. A column that may be absent is `Try(_, [Missing])`. A column whose type Roc does not decode here (json, for one), or whose name is not a Roc field name, is left out, and the decoder ignores it. A schema change reaches `Rows.roc` on the next `generate`, since cells are built before emission.

`Pronto.put(entity, id, row)` is an update, `{ op: "put", entity, id, row }`, for any record `row`, as a `Value`, so updates of different shapes share a list; `Value.of(x)` turns any encodable value into a `Value` the same way, through its Wire.

`Pronto.computation({ reads, queries, plan, finish })` answers the compute service's declare, plan and finish requests.

Writing one: [[roc-language]] has the Roc 0.1 names and traps a cell runs into, each checked in `roc/idioms`.

## What `generate` emits

`roc.ts` runs in the writer before anything reads the handlers. For each directory that holds Roc apps:

1. Each app gets `roc check` and `roc test` as written, so an error names the author's file.
2. All the apps are compiled into one `roc-cells.wasm` in that directory (`--opt=speed`, about 30 s for Snapcards' seventeen apps, which `roc build` does not cache). `PRONTO_ROC_OPT=size` builds with `--opt=size` instead: 10 s for the same apps and half the bytes, for cells that run about three times slower ([Numbers](#numbers)), so set it in a development loop and never for a release. The bundle carries a `pronto-inputs` custom section, the SHA-256 of the Roc version, the `--opt`, the platform, the shared modules and the generated sources; when they are unchanged, the build is skipped (0.1 s instead of 19 s). Each app becomes a type module (`count-step.roc` becomes `CellCountStep`), and a generated app dispatches to them: a call is the cell's name, a newline, and its input in Wire.
3. `<name>.js` is written next to each `.roc`:
   - The first line is `// roc-cell:v2:<name>`.
   - The body is a Jessie handler (or, for a computation, a top-level `throw`) that refuses to run.

Every reader that keys a handler by its `.js` path therefore reads a cell without any change: the derive, the facts, `shell.yaml`, the statics, the bijection. A runtime that knows cells loads the directory's bundle once and calls the named entry (`roc/cell.js`). One that does not fails loudly at the first call. The bundle is one more file to serve: an app with Roc handlers adds `{file: "shell/handlers/roc-cells.wasm", target: "/srv/shell/handlers/roc-cells.wasm"}` to the statics it passes to `#DefaultCluster`.

The writer refuses:

- A program that fails `roc check` or `roc test`. `roc build` still writes a module for both, and that module crashes or gives wrong answers when called.
- A `.roc` and a hand-written `.js` with the same name, or two apps whose bundle module names collide.
- A cell module whose `.roc` is gone, or a bundle with no app left.
- A bundle that imports anything other than `env.roc_panic`, `env.roc_dbg` and `env.roc_expect_failed`.

During `launch --watch`, a cell's `.roc` is not compiled on save, since Pronto HMR compiles nothing ([[pronto-hmr]]). `deno run -A <pronto>/roc.ts <appDir>` rebuilds the cells on their own (a no-op when no input changed), and the watch syncs the new `roc-cells.wasm` like any other static file.

## Fuel

After the build, `roc/fuel.ts` rewrites the bundle so that every function entry and every loop head spends one step of an exported mutable i32 global, `pronto_fuel`. A step taken at zero traps. `rocBundle(bytes, fuel)` sets the budget before each call (default `FUEL`, 10⁹, a limit for cells that never finish), throws `RangeError: Roc fuel limit exceeded (<n> steps)` on the trap, restores the stack pointer, and keeps serving later calls; `spent()` is the last call's cost. The meter is in the bytes, so a call costs the same steps in every engine, and identical inputs cost identical fuel.

omnishell's property battery (`check-battery.ts`) runs a cell through its bundle under the battery's budget and checks that determinism, as it does for Jessie with `instrument.ts`. The units differ: a Roc step is a wasm function entry or loop head, so the codec makes up much of a cell's steps. On Snapcards, `delivery_offers` spends about 15,000 steps per call and `count-step` 323; a Jessie handler spends 1 to 270. A loop that `--opt=speed` unrolled spends one step per unrolled body, not per turn.

## Numbers

Measured on Snapcards' nine Roc handlers in Deno; the Jessie figures are for the same handler run with plain `eval`, without SES:

| Build | wasm | gzip | `delivery_offers` | `count-step` | Build time |
| --- | ---: | ---: | ---: | ---: | ---: |
| one module per cell, `--opt=size` | 1.14 MB total | 416 KB | 131 µs | 2–6 µs | 6 s |
| one bundle, `--opt=size` | 404 KB | 148 KB | 145 µs | 6.1 µs | 7 s |
| one bundle, `--opt=speed` | 723 KB | 194 KB | 45 µs | 4.1 µs | 23 s |
| one bundle, `--opt=speed` with fuel, JSON | 747 KB | 195 KB | 46 µs | 5.1 µs | 23 s |
| Jessie | — | — | 5–7 µs | 0.02 µs | — |

Compiling and instantiating the bundle takes about 4 ms, once per directory. With JSON at the boundary, parsing was about 58% of a `delivery_offers` call, which is why the boundary is now Wire.

Where the work is the cell's and not the boundary's, Roc is ahead. mecha's `testdata/near-duplicates.roc` finds every pair of cards within two edits (Levenshtein, `var` and `while` loops); through mecha's cages, against the same computation in Jessie under SES, end to end with the same answer:

| Cards | Pairs | Roc cell | Jessie (SES) | Roc ahead by |
| ---: | ---: | ---: | ---: | ---: |
| 100 | 44 | 1.7 ms | 1.3 ms | 0.7× |
| 300 | 118 | 4.9 ms | 6.4 ms | 1.3× |
| 1,000 | 361 | 43 ms | 56 ms | 1.3× |
| 2,000 | 2,186 | 184 ms | 231 ms | 1.3× |
| 4,000 | 6,906 | 758 ms | 779 ms | 1.0× |

4,000 cards spend about 2×10⁸ of the 10⁹ default fuel, so this computation reaches the budget near 9,000 cards.

## Wire

`roc/platform/Wire.roc` is a format for Roc 0.1's builtin encoding protocol: it implements the parse and encode methods, and the compiler derives the decoder for any cell's input type and the encoder for its answer, records, lists, dicts, tags and `Try(_, [Missing])` fields included. `roc/cell.js` writes the input and reads the answer on the JavaScript side, with the same values `JSON.stringify` and `JSON.parse` would give: a null field and a `$` key are absent, a tag reads as JSON writes it.

- Every value is a tag byte and its body: `0` null, `1` false, `2` true, `3` a number (its text), `5` a string, `6` a list (a count, then its items), `7` an object (a count, then each key's text and value).
- A text is its UTF-8 length and bytes. A count is base-64 digits, least significant first; a digit of 64 + d continues, a digit d ends.
- `8` is an object with hidden fields, a null field or a `$` key: a count, then each hidden field's position, key and value, then the object as `7` without them. A record or a dict reads the `7` and skips the rest; a [Value](#value) puts each hidden field back where it stood.
- Every structural byte is ASCII, so a call is still a valid `Str`, and the dispatcher still splits the name at the newline.
- The derived record encoder announces every field but writes none that is `Err(Missing)`, so a record reserves its announced count's width and writes the count of fields it wrote.

On the 4 inputs captured from `delivery_offers` in the browser, and against the JSON loader and bundle it replaced:

| | JSON | Wire |
| --- | ---: | ---: |
| wasm | 805 KB | 785 KB (192 KB gzip) |
| `delivery_offers`, whole call | 117–146 µs | 84–99 µs |
| fuel per call | 23,265 / 26,062 | 15,101 / 15,648 |
| `count-step` | 5.3 µs | 2.8–3.3 µs |

A fuzz of 1,200 inputs (strings rewritten with random Unicode, 905 of them with updates to make, and types broken) gives the same answer, or the same refusal, both ways.

## Value

`pf.Value` is a value of any shape as JavaScript holds it: `Null`, `Bool`, `Num` (the text `String` gives the number), `Text`, `Many` and `Fields`, an object whose fields keep their order. It is for a cell that reads a row or a parameter whose columns it does not know, or that must answer as a Jessie handler did with `in`, a spread or `===`: `Value.field` is `undefined` as `Err(Missing)`, `dot` crashes on null as the TypeError would, `same` is `===`, `truthy`, `contains` (`in`), `set` (a spread of one key, which keeps its place), `js_string` (`String`) and `json`. Snapcards' `localize_content` and `delivery_accept` are written on it. It costs what an interpreter's object costs: fields are a list searched by key, so on a realistic input `delivery_accept` takes 84–100 µs and `localize_content` 210–245 µs, where their Jessie took 11–13 µs and 9–10 µs. Of `localize_content`'s call, encoding its 3.8 KB input in JavaScript is about 31 µs and decoding it into a Value about 40 µs; the rest is its reconciling. A cell whose columns are known should take a record (`Rows.roc`) instead.

## Text

`pf.Text` reads a string as JavaScript does, where Roc's own `Str` counts bytes and lowercases only ASCII: `fold` (`normalize("NFD")` without marks, Hangul included), `lower` (`toLowerCase`, final sigma included), `trim` and `is_space` (JavaScript's white space), `units`, `slice` and `compare` in UTF-16 code units, and `code_points`. `slice` through a surrogate pair gives U+FFFD, which is what the lone half becomes once it crosses to UTF-8. Its tables are `roc/platform/Unicode.roc`, which `roc/unicode.ts` writes from the engine that runs it (V8 15.0, Unicode 17.0); rerun it when Deno moves. Text that is all ASCII takes Roc's byte-wise functions, and `compare` is UTF-8's byte order except where the first difference is an astral code point's lead byte against one of U+E000 to U+FFFF; this halved `delivery_accept`'s fuel. A fuzz of every code point and 15,000 random strings (ASCII among them, `compare` and `units` included) gives no difference from V8. With the five cells on Value and Text, Snapcards' bundle went from 785 KB (192 KB gzip) to 1.25 MB (321 KB gzip).

## Why there is no SES

The platform's host (`roc/platform/host.zig`, built into the checked-in `host.wasm`) exports alloc and the call, and it imports only the crash and debug reports. Roc's standard library has no I/O, so the only I/O an app could have is what its platform offers, and this platform offers none. There is no global, no clock and no randomness for the cell to reach, so there is nothing for a Compartment to take away. Memory is an arena reset before every call, so one call cannot see another's heap. Both the host and the cells build byte-identically.

| Runtime | Jessie | Roc cell |
| --- | --- | --- |
| omnishell (`interpreter/screen.js`) | `evaluateRole` in SES | the route's bundle, called `({context, event}, params)` |
| omnishell `check-handlers` | loads the module | also instantiates the bundle and finds the entry |
| omnishell server renderer (edge SSR) | compiled at startup | the bundle imported compiled at deploy (`roc-bundles.js`); a Worker cannot compile wasm at run time |
| mecha compute | `cage.ts`, SES worker | `cell.ts`, a worker with no permissions |

A Roc cell is endowed with nothing. A computation that needs Crypto, Pdf and so on stays Jessie.

## Pins

`http:roc` 0.1.0 is pinned in `.mise.toml`, the locks and `distribution/config.cue`. The `0.1.0` tag (ee83568) has no release assets. `0.1.0-RC2` is the release built from that same commit, so its binaries are the ones pinned. Zig 0.17.1 is needed only to rebuild `host.wasm`:

```sh
zig build-obj -target wasm32-freestanding -O ReleaseSmall -fno-entry roc/platform/host.zig -femit-bin=roc/platform/targets/wasm32/host.wasm
```

## Serving

The bundle is a static file of the app's (`_rocStatics` in its `program.cue`), so the release addresses it like any other: `_immutable-<sha256>-roc-cells.wasm`, served as `application/wasm` and immutable, and kept by the offline service worker on first fetch. omnishell's `prefetchScreen` also asks for the bundle beside a cell it prefetches, so a screen reached offline finds it cached. Compiling it needs `'unsafe-eval'` or `'wasm-unsafe-eval'` in `script-src`; the terminal policy already grants the former. The loader, `interpreter/roc-cell.js`, is among the omnishell modules a release ships (`terminal.cue`).

## Not yet
- Folds, adapters, renderers, mecha reducer steps and database functions (pljs) remain Jessie only.
- Composed machine handlers (`create_set.js` and similar) are emitted by pronto as Jessie.
