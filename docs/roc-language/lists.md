# Lists, Dict and Set

Part of [Roc 0.1 for a cell author](../roc-language.md). Checked in [builtins.roc](../../roc/idioms/builtins.roc).

`map`, `map_with_index`, `map2`, `keep_if`, `drop_if`, `keep_oks`, `fold`, `fold_with_index`, `fold_until`, `any`, `all`, `count_if`, `contains`, `find_first`, `find_first_index`, `find_last_index`, `first`, `last`, `get`, `set`, `update`, `swap`, `append`, `prepend`, `concat`, `join`, `join_map`, `take_first`, `drop_first`, `take_last`, `sublist({ start, len })`, `split_at`, `split_if`, `repeat`, `rev`, `sort_with`, `sort_by`, `min`, `max`, `sum`, `len`, `is_empty`, `with_capacity`.

- Methods chain: `cards.keep_if(|c| c.deck == d).map(|c| c.id)`.
- A `Try` comes back from `get`, `set`, `update`, `swap`, `first`, `last`, `find_first`, `find_first_index`, `min` and `max`. `xs.swap(i, j).ok_or(xs)` when the indices are known to be in range.
- `sort_with(|a, b| ...)` takes `[Before, Same, After]`: `a.order_relative_to(b)` for numbers, `Text.compare(a, b)` for strings, `b.order_relative_to(a)` for descending. It keeps equal items in input order, as JavaScript's sort does. Chain ties with `match`:

```roc
match a.due.order_relative_to(b.due) {
    Same => Text.compare(a.id, b.id)
    o => o
}
```

## Dict and Set

`Dict.empty()`, `insert`, `get` (a `Try`, `Err(KeyNotFound)`), `contains`, `remove`, `update(k, |old| ...)` where `old` is `Try(v, [Missing])` and the answer is too, `to_list` (pairs in insertion order), `from_list`, `keys`, `values`, `fold(init, |acc, k, v| ...)`, `len`. `Set` has `empty`, `from_list`, `insert`, `contains`, `remove`, `to_list`, `union`, `len`.

Counting by key: `xs.fold(Dict.empty(), |d, x| d.update(x.key, |n| Ok(n.ok_or(0) + 1)))`. To output counts in a given order, sort `to_list()`: see [recipes](recipes.md).
