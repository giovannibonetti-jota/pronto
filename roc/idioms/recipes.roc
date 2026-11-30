app [handle] { pf: platform "./platform/main.roc" }

import pf.Pronto
import pf.Text

# The recipes of docs/roc-language/recipes.md, each checked.

Card : { id : Str, deck : Str, front : Str }

cards : List(Card)
cards = [{ id: "c2", deck: "d", front: "b" }, { id: "c1", deck: "d", front: "a" }, { id: "c3", deck: "e", front: "a" }]

front_of : Str -> Str
front_of = |id| cards.find_first(|c| c.id == id).map_ok(|c| c.front).ok_or("")

handle = Pronto.pure(|{ id }| { front: front_of(id) })

expect front_of("c1") == "a"
expect front_of("zz") == ""

count_by_front : List(Card) -> Dict(Str, U64)
count_by_front = |cs| cs.fold(Dict.empty(), |d, c| d.update(c.front, |n| Ok(n.ok_or(0) + 1)))
expect count_by_front(cards).get("a") == Ok(2)
expect count_by_front(cards).to_list() == [("b", 1), ("a", 2)]

## Most first, then by key: a Dict's pairs sorted.
top : Dict(Str, U64), U64 -> List(Str)
top = |counts, n|
    counts
    .to_list()
    .sort_with(|(ka, a), (kb, b)|
        match b.order_relative_to(a) {
            Same => Text.compare(ka, kb)
            o => o
        })
    .take_first(n)
    .map(|(k, _)| k)
expect top(count_by_front(cards), 1) == ["a"]

dedupe : List(Str) -> List(Str)
dedupe = |xs| xs.fold([], |seen, x| if seen.contains(x) seen else seen.append(x))
expect dedupe(["b", "a", "b", "c", "a"]) == ["b", "a", "c"]

best_streak : List(Bool) -> U64
best_streak = |oks| {
    end = oks.fold({ run: 0, best: 0 }, |s, ok| if ok { run: s.run + 1, best: s.best.max(s.run + 1) } else { ..s, run: 0 })
    end.best
}
expect best_streak([Bool.True, Bool.True, Bool.False, Bool.True]) == 2

median : List(U64) -> U64
median = |xs| {
    s = xs.sort_with(|a, b| a.order_relative_to(b))
    n = s.len()
    if n == 0 {
        0
    } else if n % 2 == 1 {
        s.get(n // 2).ok_or(0)
    } else {
        (s.get(n // 2 - 1).ok_or(0) + s.get(n // 2).ok_or(0)) // 2
    }
}
expect median([5, 1, 4, 2]) == 3
expect median([3, 1, 2]) == 2
expect median([]) == 0

lines : Str -> List(Str)
lines = |text| Str.split_on(text, "\n").map(|l| Str.drop_suffix(l, "\r"))
expect lines("a,b\r\nc") == ["a,b", "c"]

## Numbered lines that pass or fail, as a fold carrying both lists.
Parsed : { ok : List(Str), errors : List({ line : U64, reason : Str }) }
parse : List(Str) -> Parsed
parse = |ls|
    ls.fold_with_index({ ok: [], errors: [] }, |acc, l, i|
        if Str.is_empty(Str.trim(l)) { ..acc, errors: acc.errors.append({ line: i + 1, reason: "empty" }) } else { ..acc, ok: acc.ok.append(Str.trim(l)) })
expect parse(["a", " ", "b "]) == { ok: ["a", "b"], errors: [{ line: 2, reason: "empty" }] }

lehmer : U64 -> U64
lehmer = |seed| (seed * 48271) % 2147483647
expect lehmer(1) == 48271

## Fisher–Yates with a seeded generator: swap returns a Try.
shuffle : List(Str), U64 -> List(Str)
shuffle = |xs, seed| {
    var $s = seed
    var $out = xs
    var $i = xs.len()
    while $i > 1 {
        $s = lehmer($s)
        j = $s % $i
        $i = $i - 1
        $out = $out.swap($i, j).ok_or($out)
    }
    $out
}
expect shuffle(["a", "b", "c"], 1).len() == 3
expect shuffle(["a", "b", "c"], 1).sort_with(Text.compare) == ["a", "b", "c"]

expect [3, 9, 4].fold_with_index({ at: 0, best: 0 }, |m, x, i| if x > m.best { at: i, best: x } else m).at == 1
expect cards.sort_with(|a, b| Text.compare(a.front, b.front)).map(|c| c.id) == ["c1", "c3", "c2"]
