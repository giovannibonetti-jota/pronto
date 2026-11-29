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

`Pronto.pure(f)` decodes the call's JSON, `{ context, event, params }`, into the type `f` takes, and encodes `f`'s answer back. A field that is absent or `null` decodes as `Err(Missing)` when its type is `Try(_, [Missing])`. Keys starting with `$` are dropped before the call: they are the sync layer's bookkeeping on a row (`$synced`, `$key`, and so on), not columns, and a row read as `Dict(Str, Str)` could not decode them. Any other mismatch crashes: a missing field is named, but Roc 0.1 reports a value of the wrong type as `Invalid JSON`, naming nothing. `shell/handlers/Rows.roc` gives a record per entity of the schema, as the last generation wrote it to `shell/shell.json`: a cell writes `List(Rows.DeliveryDraft)` instead of restating the columns. A column that may be absent is `Try(_, [Missing])`. A column whose type Roc does not decode here (json, for one), or whose name is not a Roc field name, is left out, and the decoder ignores it. A schema change reaches `Rows.roc` on the next `generate`, since cells are built before emission.

`Pronto.computation({ reads, queries, plan, finish })` answers the compute service's declare, plan and finish requests.

## What `generate` emits

`roc.ts` runs in the writer before anything reads the handlers. For each directory that holds Roc apps:

1. Each app gets `roc check` and `roc test` as written, so an error names the author's file.
2. All the apps are compiled into one `roc-cells.wasm` in that directory (`--opt=speed`). Each app becomes a type module (`count-step.roc` becomes `CellCountStep`), and a generated app dispatches to them: a call is the cell's name, a newline, and its JSON.
3. `<name>.js` is written next to each `.roc`:
   - The first line is `// roc-cell:v2:<name>`.
   - The body is a Jessie handler (or, for a computation, a top-level `throw`) that refuses to run.

Every reader that keys a handler by its `.js` path therefore reads a cell without any change: the derive, the facts, `shell.yaml`, the statics, the bijection. A runtime that knows cells loads the directory's bundle once and calls the named entry (`roc/cell.js`). One that does not fails loudly at the first call. The bundle is one more file to serve: an app with Roc handlers adds `{file: "shell/handlers/roc-cells.wasm", target: "/srv/shell/handlers/roc-cells.wasm"}` to the statics it passes to `#DefaultCluster`.

The writer refuses:

- A program that fails `roc check` or `roc test`. `roc build` still writes a module for both, and that module crashes or gives wrong answers when called.
- A `.roc` and a hand-written `.js` with the same name, or two apps whose bundle module names collide.
- A cell module whose `.roc` is gone, or a bundle with no app left.
- A bundle that imports anything other than `env.roc_panic`, `env.roc_dbg` and `env.roc_expect_failed`.

During `launch --watch`, a cell's `.roc` is not compiled on save, since Pronto HMR compiles nothing ([[pronto-hmr]]). `deno run -A <pronto>/roc.ts <appDir>` rebuilds the cells on their own, and the watch syncs the new `roc-cells.wasm` like any other static file.

## Fuel

After the build, `roc/fuel.ts` rewrites the bundle so that every function entry and every loop head spends one step of an exported mutable i32 global, `pronto_fuel`. A step taken at zero traps. `rocBundle(bytes, fuel)` sets the budget before each call (default `FUEL`, 10⁹, a limit for cells that never finish), throws `RangeError: Roc fuel limit exceeded (<n> steps)` on the trap, restores the stack pointer, and keeps serving later calls; `spent()` is the last call's cost. The meter is in the bytes, so a call costs the same steps in every engine, and identical inputs cost identical fuel.

omnishell's property battery (`check-battery.ts`) runs a cell through its bundle under the battery's budget and checks that determinism, as it does for Jessie with `instrument.ts`. The units differ: a Roc step is a wasm function entry or loop head, so the JSON codec makes up most of a cell's steps. On Snapcards, a cell spends 870 to 28,000 steps per call; a Jessie handler spends 1 to 270. A loop that `--opt=speed` unrolled spends one step per unrolled body, not per turn.

## Numbers

Measured on Snapcards' nine Roc handlers in Deno; the Jessie figures are for the same handler run with plain `eval`, without SES:

| Build | wasm | gzip | `delivery_offers` | `count-step` | Build time |
| --- | ---: | ---: | ---: | ---: | ---: |
| one module per cell, `--opt=size` | 1.14 MB total | 416 KB | 131 µs | 2–6 µs | 6 s |
| one bundle, `--opt=size` | 404 KB | 148 KB | 145 µs | 6.1 µs | 7 s |
| one bundle, `--opt=speed` | 723 KB | 194 KB | 45 µs | 4.1 µs | 23 s |
| one bundle, `--opt=speed` with fuel (emitted) | 747 KB | 195 KB | 46 µs | 5.1 µs | 23 s |
| Jessie | — | — | 5–7 µs | 0.02 µs | — |

Compiling and instantiating the bundle takes about 4 ms, once per directory. A call is mostly JSON crossing the boundary: `JSON.stringify`, a copy into wasm memory, the Roc decoder, the encoder, then `JSON.parse`.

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
