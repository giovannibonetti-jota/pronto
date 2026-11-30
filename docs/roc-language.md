# Roc 0.1 for a cell author

Start here, then open only the page your cell needs. Roc 0.1 is new and its names differ from Elm's, Haskell's, Rust's and JavaScript's; guessing them is where time goes, so look a name up before writing it. Every example in these pages is an `expect` in [roc/idioms](../roc/idioms/), which `roc.test.ts` builds; copy from there. The full API is `src/build/roc/Builtin.roc` in Roc's source: search it for `name :`.

## Before the first `roc check`

- **Shadowing fails the gate.** A local with the name of another one, or of a module-level one, is a warning, and the gate refuses any warning: name every local apart.
- **These return a `Try`, not the value:** `List.get`, `set`, `update`, `swap`, `first`, `last`, `find_first`, `max`; `Dict.get`; `U64.from_str`. Take `.ok_or(fallback)`, `.map_ok(f)` or `match`.
- **A literal nothing else types is a decimal:** `var $n = 0` counted up prints `"2.0"`. Write `0.U64` (a `var` takes no annotation; `var $n : U64 = 0` does not parse).
- **Names you will guess that do not exist:** `List.range` (`0..<n`), `List.reverse` (`rev`), `List.walk` (`fold`), `Num.min` (`a.min(b)`), `list.join_with` (`Str.join_with`). The rest are in [names](roc-language/names.md).
- **`U64` below zero crashes the cell** (`Integer subtraction overflowed`): compare first, or use `I64`, `minus_saturated` or `abs_diff`.
- **Strings as JavaScript sees them are `pf.Text`**: `Text.compare` for `<` and sorting, `Text.trim`, `Text.lower`, `Text.units` for `.length`. `Str`'s own are byte-wise.
- **Types several cells share go in one module** (`Deck := [].{ Card : {...} }`), or in the emitted `Rows.roc`, never restated per cell: see [cell](roc-language/cell.md).
- `has` is reserved; `type` is fine as a field name. A nominal type compares with `==` only if it defines `is_eq`.
- Read the first `──` block of the gate's output; the rest usually follows from it.

## Pages

| Open | When you |
| --- | --- |
| [names](roc-language/names.md) | reach for a function from another language |
| [cell](roc-language/cell.md) | start a cell: input types, absent fields, answers, shared types, tests |
| [control flow](roc-language/control-flow.md) | write a loop, an early return, `?`, a `match` or a record update |
| [lists](roc-language/lists.md) | map, fold, sort, search a list, or use `Dict` and `Set` |
| [text](roc-language/text.md) | split, trim, compare or measure a string |
| [numbers](roc-language/numbers.md) | pick an integer type, round, convert or work with bits |
| [recipes](roc-language/recipes.md) | translate a common JavaScript shape: find or default, count by key, top n, dedupe, streak, median, numbered errors, seeded shuffle |
