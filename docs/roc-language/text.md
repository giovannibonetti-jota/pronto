# Text

Part of [Roc 0.1 for a cell author](../roc-language.md). Checked in [builtins.roc](../../roc/idioms/builtins.roc).

`Str` is UTF-8 bytes. Its own functions are byte-wise and ASCII-only: `Str.split_on`, `split_first`, `join_with(list, sep)`, `starts_with`, `ends_with`, `contains`, `replace_each`, `drop_prefix`, `drop_suffix`, `trim`, `with_ascii_lowercased`, `count_utf8_bytes`, `is_empty`, `to_utf8`, `from_utf8_lossy`.

Where the spec says what JavaScript does, use `pf.Text` ([Text](../roc.md#text)), whose answers are JavaScript's:

| JavaScript | `pf.Text` |
| --- | --- |
| `s.length` | `Text.units(s)` |
| `s.slice(0, n)` | `Text.slice(s, n)` |
| `a < b`, `sort()` on strings | `Text.compare(a, b)`, `Before` when `a < b` |
| `s.trim()` | `Text.trim(s)` |
| `s.toLowerCase()` | `Text.lower(s)` |
| `s.normalize("NFD").replace(/\p{M}/gu, "")` | `Text.fold(s)` |
| `/\s/.test(c)` for one code point | `Text.is_space(c)`, `c` a `U32` |
| `[...s]`, `String.fromCodePoint` | `Text.code_points(s)`, `Text.from_code_points(cs)` |

An accent-insensitive key is `Text.lower(Text.fold(s))`. Lines from pasted text: `Str.split_on(text, "\n").map(|l| Str.drop_suffix(l, "\r"))`. Interpolation takes a `Str`: `"${n.to_str()}"`.
