# Names: what you reach for, what Roc 0.1 calls it

Part of [Roc 0.1 for a cell author](../roc-language.md). Checked in [builtins.roc](../../roc/idioms/builtins.roc).

| You reach for | Roc 0.1 |
| --- | --- |
| `Result`, `Maybe`, `Option`, `undefined` | `Try(T, [Missing])`, `Ok(x)`, `Err(Missing)` |
| `Num.min`, `Math.max`, `Num.toStr` | methods on the value or its type: `a.min(b)`, `U64.max(a, b)`, `n.to_str()` |
| `clamp` | `n.max(lo).min(hi)` |
| `List.range`, `range(n)` | `0..<n` or `1..=n`, `.iter().collect()` for a list; `U64.until(a, b).collect()` |
| `List.reverse`, `reversed` | `List.rev` |
| `List.walk`, `reduce`, `foldl` | `List.fold(list, init, \|acc, x\| ...)`; with the index, `fold_with_index` |
| `filter`, `reject` | `keep_if`, `drop_if` |
| `find`, `findIndex`, `indexOf` | `find_first` (a `Try`), `find_first_index` (a `Try`) |
| `some`, `every`, `includes` | `any`, `all`, `contains` |
| `slice(a, b)`, `take`, `drop` | `sublist({ start: a, len: b - a })`, `take_first`, `drop_first` |
| `flat`, `flatMap` | `join`, `join_map` |
| `push`, `unshift`, `[...a, ...b]` | `append`, `prepend`, `concat` |
| `list.join(sep)`, `join_with` on a list | `Str.join_with(list, sep)`, a function of `Str` |
| `str.length`, `Str.len` | `Text.units` (JavaScript's length) or `Str.count_utf8_bytes` |
| `toLowerCase`, `trim`, `normalize`, `<` on strings | `Text.lower`, `Text.trim`, `Text.fold`, `Text.compare` |
| `split`, `startsWith`, `replaceAll` | `Str.split_on`, `Str.starts_with`, `Str.replace_each` |
| `parseInt`, `Number(s)` | `U64.from_str(s)`, `I64.from_str(s)`: a `Try` |
| `&`, `\|`, `<<` | `a.bitwise_and(b)`, `bitwise_or`, `shl_wrap(n)` |
| `Map`, `Set`, `obj[key] ??= 0` | `Dict`, `Set`; `d.update(k, \|n\| Ok(n.ok_or(0) + 1))` |
| `compare` returning a number | `order_relative_to` and `Text.compare` return `Before`, `Same` or `After` |
| regex | none: write the scan over `Str.to_utf8` or `Text.code_points` |
