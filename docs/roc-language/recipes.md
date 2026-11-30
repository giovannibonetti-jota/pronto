# Recipes

Part of [Roc 0.1 for a cell author](../roc-language.md). JavaScript shapes handlers keep needing, in Roc; each is a function with its `expect`s in [recipes.roc](../../roc/idioms/recipes.roc).

| JavaScript | Roc |
| --- | --- |
| `cards.find(c => c.id === id)?.front ?? ""` | `cards.find_first(\|c\| c.id == id).map_ok(\|c\| c.front).ok_or("")` |
| `counts[k] = (counts[k] ?? 0) + 1` in a loop | `xs.fold(Dict.empty(), \|d, x\| d.update(x.k, \|n\| Ok(n.ok_or(0) + 1)))` |
| `[...new Set(xs)]`, order kept | `xs.fold([], \|seen, x\| if seen.contains(x) seen else seen.append(x))` |
| index of the largest | `xs.fold_with_index({ at: 0, best: 0 }, \|m, x, i\| if x > m.best { at: i, best: x } else m).at` |
| `text.split(/\r?\n/)` | `Str.split_on(text, "\n").map(\|l\| Str.drop_suffix(l, "\r"))` |
| `(seed * 48271) % 2147483647` | the same in `U64`; it cannot overflow |

The longer ones, in recipes.roc:

- **Top n by count, ties by key:** `top` sorts `to_list()` with `b.order_relative_to(a)` and then `Text.compare` on the key.
- **Best streak:** `best_streak` folds a `{ run, best }` record.
- **Median, floored on an even count:** `median` sorts, then reads with `get(...).ok_or(0)`.
- **Accepted lines and numbered errors in one pass:** `parse` folds `{ ok, errors }` with `fold_with_index`, the line number being `i + 1`.
- **Seeded shuffle:** `shuffle` is Fisher–Yates with `var`, `while` and `swap(i, j).ok_or(...)`.
