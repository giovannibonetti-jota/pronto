# Numbers

Part of [Roc 0.1 for a cell author](../roc-language.md). Checked in [builtins.roc](../../roc/idioms/builtins.roc).

- Integers are `U8`…`U64` and `I8`…`I64`; a literal takes its type from use, or a suffix: `5.U64`. One that nothing types, such as a counter that only ever meets other literals and `to_str`, is a `Dec` and prints `"2.0"`; `var` takes no annotation, so give its literal the suffix: `var $n = 0.U64`. Use `I64` for anything that may go below zero (days, deltas); `U64` there crashes the cell.
- `//` divides integers, `%` is the remainder.
- Methods: `min`, `max`, `abs`, `abs_diff`, `minus_saturated`, `to_str`, `from_str` (a `Try`), `order_relative_to`, `is_even`, `pow`.
- Conversions are named by what can go wrong: `to_u64` where it cannot fail, `to_u8_wrap` and `to_u8_try` where it can, `to_i64_wrap` from `U64`.
- `F64` has `round_to_i64_try`, `floor_to_i64_try` and the like. Keep integers where the spec allows: JavaScript's `Math.round(p / q)` for non-negative integers is `(2 * p + q) // (2 * q)`, and `Math.floor(p / q)` is `p // q`.
- A JSON number in the answer is `Num(n.to_str())` in a `Value`, or the integer itself in a record.
- Bits: `bitwise_and`, `bitwise_or`, `bitwise_xor`, `shl_wrap`, `shr_wrap`, `shr_zf_wrap`.
