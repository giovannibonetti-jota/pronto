# Control flow

Part of [Roc 0.1 for a cell author](../roc-language.md). Checked in [cells.roc](../../roc/idioms/cells.roc).

Roc is functional but not only that: `for`, `while`, `var` and `return` are ordinary tools, not escape hatches. Prefer whichever reads closer to the spec; a loop with a `var` is as pure as a `fold`.

```roc
for x in xs { if x % 2 == 0 { return x } }    # early return from the function
for i in 0..<n { $total = $total + i }         # after `var $total = 0`
while $left > 1 { $left = $left // 2 }          # `var` names start with $
x = U64.from_str(a)?                            # ? returns the Err
match xs { [first, ..] => first, [] => fallback }
{ ..r, a: r.a + 1 }                             # record update
"x=${n.to_str()}"                               # interpolation takes a Str
```

- `if` is an expression: `if c a else b`, or with blocks, `if c { ... } else { ... }`. Chain with `else if`.
- A lambda is `|a, b| a + b`; destructure in it: `|{ id, box }|`, `|(k, v)|`.
- A block `{ ... }` binds names and ends in its value. A `var $x` may be reassigned inside the function that declares it, loops included.
- `match` must cover every case; `_` covers the rest. A tag carries values: `Ok(x)`, `Err(Missing)`.
- `return` leaves the whole function from inside any block or loop, which is how a guard at the top of a handler reads.
