app [handle] { pf: platform "./platform/main.roc" }

import pf.Pronto
import pf.Text
import pf.Value

# Builtins named in docs/roc-language: lists, Dict and Set, text, numbers, Value.

double : { n : U64 } -> { n : U64 }
double = |{ n }| { n: n * 2 }

handle = Pronto.pure(double)

# Lists.
expect List.rev([1, 2, 3]) == [3, 2, 1]
expect (0..<3).iter().collect() == [0, 1, 2]
expect (1..=3).iter().fold(0, |acc, i| acc + i) == 6
expect U64.until(0, 3).collect() == [0, 1, 2]
expect List.repeat(0, 3) == [0, 0, 0]
expect List.map_with_index(["x", "y"], |s, i| "${s}${i.to_str()}") == ["x0", "y1"]
expect List.map2([1, 2], [10, 20], |a, b| a + b) == [11, 22]
expect [1, 2, 3, 4].keep_if(|x| x > 2) == [3, 4]
expect [1, 2, 3].fold(0, |acc, x| acc + x) == 6
expect [5, 6].fold_with_index(0, |acc, x, i| acc + x * i) == 6
expect ["a", "b"].find_first_index(|s| s == "b") == Ok(1)
expect List.get([7, 8], 5).is_err()
expect List.set([7, 8], 1, 9) == Ok([7, 9])
expect List.update([7, 8], 0, |x| x + 1).ok_or([]) == [8, 8]
expect List.swap([7, 8], 0, 1).ok_or([]) == [8, 7]
expect List.sublist([1, 2, 3, 4], { start: 1, len: 2 }) == [2, 3]
expect [1, 2, 3].take_first(2) == [1, 2]
expect [1, 2, 3].drop_first(1) == [2, 3]
expect [[1], [2, 3]].join() == [1, 2, 3]
expect ["a", "b"].contains("b")
expect [3, 1, 2].sort_with(|a, b| a.order_relative_to(b)) == [1, 2, 3]
# sort_with keeps equal items in their input order, as JavaScript's sort does.
expect [{ k: 1, t: "a" }, { k: 0, t: "b" }, { k: 1, t: "c" }, { k: 0, t: "d" }].sort_with(|a, b| a.k.order_relative_to(b.k)).map(|r| r.t) == ["b", "d", "a", "c"]
expect [2, 9, 4].max() == Ok(9)
# Ties chained with match: by due, then by id.
by_due_then_id : { due : U64, id : Str }, { due : U64, id : Str } -> [Before, Same, After]
by_due_then_id = |a, b|
    match a.due.order_relative_to(b.due) {
        Same => Text.compare(a.id, b.id)
        o => o
    }
expect [{ due: 2, id: "b" }, { due: 1, id: "z" }, { due: 2, id: "a" }].sort_with(by_due_then_id).map(|r| r.id) == ["z", "a", "b"]

# Strings: Str is UTF-8 bytes; Text reads them as JavaScript does.
expect Str.join_with(["a", "b"], ", ") == "a, b"
expect Str.split_on("a,b,,c", ",") == ["a", "b", "", "c"]
expect Str.starts_with("deck-1", "deck")
expect Str.trim("  x ") == "x"
expect Str.replace_each("a-b-c", "-", "+") == "a+b+c"
expect "x=${(42.U64).to_str()}" == "x=42"
expect Str.count_utf8_bytes("Ação") == 6
expect Text.units("🎴a") == 3
expect Text.lower(Text.fold("Ação")) == "acao"
expect Text.compare("B", "a") == Before
expect Text.slice("abcdef", 3) == "abc"
expect Text.code_points("é🎴").len() == 2

# Numbers.
expect 7 // 2 == 3
expect 7 % 3 == 1
expect (5.U64).min(3) == 3
expect U64.max(5, 3) == 5
expect 6.U64.bitwise_and(3) == 2
expect U64.from_str("12") == Ok(12)
expect (300.U64).to_u8_wrap() == 44
expect (3.U8).to_u64() == 3
expect (-4.I64).abs() == 4
expect (2.U64).to_i64_wrap() - 5 == -3
# JavaScript's Math.round(p / q) for non-negative integers.
expect (2 * 5 + 8) // (2 * 8) == 1
expect (2 * 1 + 2) // (2 * 2) == 1
expect (2 * 3 + 8) // (2 * 8) == 0

# Dict and Set; to_list keeps insertion order.
expect Dict.empty().insert("a", 1).get("a") == Ok(1)
expect Dict.empty().insert("a", 1).get("b") == Err(KeyNotFound)
expect Dict.from_list([("a", 1), ("b", 2)]).len() == 2
expect Dict.empty().insert("b", 1).insert("a", 2).to_list() == [("b", 1), ("a", 2)]
expect Dict.empty().update("a", |n| Ok(n.ok_or(0) + 1)).get("a") == Ok(1)
expect Set.from_list(["b", "a", "b"]).len() == 2
expect Set.empty().insert("x").contains("x")

# Value: rows of any shape, as JavaScript holds them.
expect Value.field(Fields([{ key: "a", value: Null }]), "a") == Ok(Null)
expect Value.field(Fields([]), "a") == Err(Missing)
expect Value.truthy(Text(""))
    == Bool.False

# Named in docs/roc-language/numbers.md and text.md.
expect (6.U64).bitwise_xor(3) == 5
expect (8.U64).shr_wrap(2) == 2
expect (3.U64).minus_saturated(5) == 0
expect (3.U64).abs_diff(5) == 2
expect Text.is_space(' ')
expect Text.from_code_points(Text.code_points("Sé")) == "Sé"
expect [3, 1].min() == Ok(1)
expect List.first([]) == Err(ListWasEmpty)
expect [[1], [2]].join_map(|xs| xs.append(0)) == [1, 0, 2, 0]
expect Str.drop_prefix("deck-1", "deck-") == "1"

# A literal nothing else types is a Dec; a suffix makes it an integer.
expect (2).to_str() == "2.0"
expect (2.U64).to_str() == "2"
count_up : List(Str) -> Str
count_up = |xs| {
    var $n = 0.U64
    for _x in xs {
        $n = $n + 1
    }
    $n.to_str()
}
expect count_up(["a", "b"]) == "2"
