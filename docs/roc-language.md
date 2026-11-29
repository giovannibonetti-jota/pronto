# Roc 0.1 for a cell author

What to write when a cell ([[roc]]) needs it. Roc 0.1 is a week old and its names differ from Elm's, Haskell's, Rust's and JavaScript's; guessing them is where time goes. Every example here is an `expect` in [roc/idioms.roc](../roc/idioms.roc), which `roc.test.ts` builds. The full API is `src/build/roc/Builtin.roc` in Roc's source; search it for `name :` before inventing a function.

## Names that are not what you expect

| You reach for | Roc 0.1 |
| --- | --- |
| `Result`, `Num.min`, `Num.toStr` | `Try`; methods on the value or its type: `a.min(b)` or `U64.min(a, b)`, `n.to_str()` |
| `List.range`, `List.reverse`, `List.walk` | `0..<n` or `1..=n` (`.iter().collect()` for a list), `U64.until(a, b)`; `List.rev`; `List.fold` |
| `list.join_with(sep)` | `Str.join_with(list, sep)`: a function of `Str`, not a list method |
| `clamp`, `Str.len`, regex | `n.max(lo).min(hi)`; `Str.count_utf8_bytes` or `Text.units`; none, write the scan |
| `&`, `|`, `<<` | `a.bitwise_and(b)`, `bitwise_or`, `shl_wrap(n)` |
| `toLowerCase`, `trim`, `normalize`, `<` on strings | `Text.lower`, `Text.trim`, `Text.fold`, `Text.compare` (JavaScript's results); `Str`'s own functions are byte-wise and ASCII-only |

## What fails the gate

- A name that shadows another, module-level ones included, is a warning, and `roc check` fails on any warning: name locals apart.
- `has` is reserved; `type` is fine as a field name.
- `U64` arithmetic that would go below zero crashes the cell (`Integer subtraction overflowed`): compare first, or use `I64` (`to_i64_wrap`), `minus_saturated` or `abs_diff`.
- `List.get`, `List.set`, `List.update` and `List.swap` return a `Try`, not the list: `.ok_or(fallback)` or `match`.
- A nominal type (`X := ...`) compares with `==` only if it defines `is_eq`.
- `roc build` writes wasm even for a program that does not check; pronto refuses it, so read the first `──` block of the gate's output.

## Control flow

```roc
for x in xs { if x % 2 == 0 { return x } }    # early return from the function
for i in 0..<n { $total = $total + i }         # after `var $total = 0`
while $left > 1 { $left = $left // 2 }          # `var` names start with $
x = U64.from_str(a)?                            # ? returns the Err
match xs { [first, ..] => first, [] => fallback }
{ ..r, a: r.a + 1 }                             # record update
"x=${n.to_str()}"                               # interpolation takes a Str
```

`if` is an expression: `if c a else b`. `//` divides integers, `%` is the remainder. A lambda is `|a, b| a + b`.

## Lists

`map`, `map_with_index`, `map2`, `keep_if`, `drop_if`, `keep_oks`, `fold`, `fold_with_index`, `fold_until`, `any`, `all`, `count_if`, `contains`, `find_first`, `find_first_index`, `find_last_index`, `first`, `last`, `get`, `set`, `update`, `append`, `prepend`, `concat`, `join`, `join_map`, `take_first`, `drop_first`, `take_last`, `sublist({ start, len })`, `split_at`, `split_if`, `repeat`, `rev`, `sort_with`, `sort_by`, `min`, `max`, `sum`, `len`, `is_empty`, `with_capacity`.

`sort_with(|a, b| ...)` takes `[Before, Same, After]` (`a.order_relative_to(b)` for numbers, `Text.compare` for strings) and keeps equal items in their input order, as JavaScript's sort does. Chain ties with `match`: `match a.due.order_relative_to(b.due) { Same => ..., o => o }`.

## Strings

`Str` is UTF-8: `Str.to_utf8`, `Str.from_utf8_lossy`, `split_on`, `split_first`, `starts_with`, `ends_with`, `contains`, `replace_each`, `drop_prefix`, `trim`, `with_ascii_lowercased`, `count_utf8_bytes`, `is_empty`. For what JavaScript would answer, take `pf.Text` ([[roc#text]]): `fold`, `lower`, `trim`, `is_space`, `units` and `slice` in UTF-16 units, `compare` as `<` does, `code_points` and `from_code_points`.

## Numbers

Integers are `U8`…`U64`, `I8`…`I64`; a literal takes its type from use, or a suffix: `5.U64`. Methods: `min`, `max`, `abs`, `abs_diff`, `to_str`, `from_str` (a `Try`), `order_relative_to`, `is_even`, `pow`, and conversions named by what can go wrong: `to_u64` where it cannot fail, `to_u8_wrap` and `to_u8_try` where it can. `F64` has `round_to_i64_try`, `floor_to_i64_try` and the like. JavaScript's `Math.round(p / q)` for non-negative integers is `(2 * p + q) // (2 * q)`.

## Input and output

- Type the input as a record. A field that may be absent or null is `Try(T, [Missing])`; a nested record may be one too. Fields the type does not name are ignored.
- An answer whose parts differ in shape (updates whose rows differ, say) is a `pf.Value`: `Fields([{ key: "op", value: Text("put") }, ...])`, `Many([...])`, `Num(n.to_str())`. A record answer writes its keys sorted, which no reader minds.
- A row of unknown columns is a `Value` ([[roc#value]]): `Value.field` is `Err(Missing)` where JavaScript reads `undefined`.
- `shell/handlers/Rows.roc` names each schema entity's row: take `List(Rows.Flashcard)` rather than restating columns, and a schema change becomes a compile error.

## Tests

`expect` at the top level runs under the gate's `roc test`; a failing one fails the build. `dbg x` prints while testing.
