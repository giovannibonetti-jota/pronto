# Roc 0.1 for a cell author

Start here, then open only the page your cell needs. Roc reads like a middle ground between Elm and Ruby: Elm's pure functions, tags and exhaustive `match`, with Ruby's method chains (`xs.keep_if(...).map(...)`), blocks, `var`, `for` and early `return`. It infers every type: annotate only the handler's input, which the decoder needs, and leave helpers, locals and the answer unannotated. Roc 0.1 is new and its names differ from Elm's, Haskell's, Rust's and JavaScript's; guessing them is where time goes, so look a name up before writing it. Every example in these pages is an `expect` in [roc/idioms](../roc/idioms/), which `roc.test.ts` builds; copy from there. The full API is `src/build/roc/Builtin.roc` in Roc's source: search it for `name :`.

## Imperative code is allowed

Unlike Haskell, Elm or most functional languages, Roc has `for` loops, `while`, early `return` and local variables (`var $n = 0.U64`, reassigned with `$n = $n + 1`). A function stays pure: a `var` lives only inside the function that declares it. Use them freely; a JavaScript loop with an accumulator and a guard that returns early translate line for line, and are often shorter and clearer than a `fold`:

```roc
for card in cards {
    if card.id == wanted {
        return card.front
    }
}
var $total = 0.U64
for a in answers { if a.ok { $total = $total + 1 } }
```

Details are in [control flow](roc-language/control-flow.md).

## Before the first `roc check`

- **Shadowing fails the gate.** A local with the name of another one, or of a module-level one, is a warning, and the gate refuses any warning: name every local apart.
- **These return a `Try`, not the value:** `List.get`, `set`, `update`, `swap`, `first`, `last`, `find_first`, `max`; `Dict.get`; `U64.from_str`. Take `.ok_or(fallback)`, `.map_ok(f)` or `match`.
- **A literal nothing else types is a decimal:** `var $n = 0` counted up prints `"2.0"`. Write `0.U64` (a `var` takes no annotation; `var $n : U64 = 0` does not parse).
- **Names you will guess that do not exist:** `List.range` (`0..<n`), `List.reverse` (`rev`), `List.walk` (`fold`), `Num.min` (`a.min(b)`), `list.join_with` (`Str.join_with`). The rest are in [names](roc-language/names.md).
- **`U64` below zero crashes the cell** (`Integer subtraction overflowed`): compare first, or use `I64`, `minus_saturated` or `abs_diff`.
- **Strings as JavaScript sees them are `pf.Text`**: `Text.compare` for `<` and sorting, `Text.trim`, `Text.lower`, `Text.units` for `.length`. `Str`'s own are byte-wise.
- **Annotate the input, nothing else.** `f : { context : ..., event : ..., params : ... } -> _` with `List(_)` for rows whose columns inference finds from use; an `ok_or` alone does not fix a type, so every field the cell reads through `Try` is named there. A type alias may not hold `_`: write the shape inline in the annotation.
- **A helper used with two record types goes at the top level.** Top-level functions are generic; a local lambda (`has = |xs, id| ...` inside the handler) used with two different row types fails to check, and can crash the compiler.
- **Spell out a column's number type** in the input (`ms : U64`, `box : I64`) when it only meets literals, and give an `expect` typed values rather than bare `[]`: otherwise there is nothing for inference to go on.
- **Answer with plain records:** `{ updates: [Pronto.put("review", id, { box, due })] }`. `Pronto.put` takes any record as the row, so updates of different shapes share one list; `Value.of(x)` does the same for any other value. Hand-built `Fields` are for reading rows of unknown columns.
- `has` is reserved; `type` is fine as a field name. A nominal type compares with `==` only if it defines `is_eq`.
- Read the first `──` block of the gate's output; the rest usually follows from it.

## Pages

| Open | When you |
| --- | --- |
| [names](roc-language/names.md) | reach for a function from another language |
| [cell](roc-language/cell.md) | start a cell: the input annotation, absent fields, answers, tests |
| [control flow](roc-language/control-flow.md) | write a loop, an early return, `?`, a `match` or a record update |
| [lists](roc-language/lists.md) | map, fold, sort, search a list, or use `Dict` and `Set` |
| [text](roc-language/text.md) | split, trim, compare or measure a string |
| [numbers](roc-language/numbers.md) | pick an integer type, round, convert or work with bits |
| [recipes](roc-language/recipes.md) | translate a common JavaScript shape: find or default, count by key, top n, dedupe, streak, median, numbered errors, seeded shuffle |
