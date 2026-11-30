app [handle] { pf: platform "./platform/main.roc" }

import pf.Pronto
import pf.Text
import pf.Value
import Deck

# The cell, control flow and patterns of docs/roc-language: roc.test.ts builds
# this directory, so `roc check` and each `expect` run on every change.

## Input: an absent or null field is Err(Missing) when typed Try(_, [Missing]);
## `type` is a field name like any other. Fields the type leaves out are ignored.
Event : { type : Try(Str, [Missing]), id : Try(Str, [Missing]) }

Rows : { card : Try(List(Deck.Card), [Missing]) }

Input : { context : { rows : Try(Rows, [Missing]) }, event : Try(Event, [Missing]), params : { deck_id : Str } }

## One update, as JavaScript writes { op: "put", entity, id, row }.
put : Str, Str, List({ key : Str, value : Value }) -> Value
put = |entity, id, row|
    Fields([
        { key: "op", value: Text("put") },
        { key: "entity", value: Text(entity) },
        { key: "id", value: Text(id) },
        { key: "row", value: Fields(row) },
    ])

## Output of mixed shapes: build a Value.
summary : Input -> Value
summary = |{ context, event, params }| {
    none = Fields([{ key: "updates", value: Many([]) }])
    kind = match event {
        Ok(e) => e.type.ok_or("")
        Err(Missing) => ""
    }
    if kind != "click" {
        return none
    }
    rows = context.rows.ok_or({ card: Err(Missing) })
    cards = Deck.in_deck(rows.card.ok_or([]), params.deck_id)
    Fields([{ key: "updates", value: Many([put("tally", params.deck_id, [{ key: "kind", value: Text(kind) }, { key: "cards", value: Num(cards.len().to_str()) }])]) }])
}

handle = Pronto.pure(summary)

expect summary({ context: { rows: Err(Missing) }, event: Err(Missing), params: { deck_id: "d" } }) == Fields([{ key: "updates", value: Many([]) }])
expect summary({ context: { rows: Ok({ card: Ok([{ id: "a", deck: "d", front: "x" }, { id: "b", deck: "e", front: "y" }]) }) }, event: Ok({ type: Ok("click"), id: Err(Missing) }), params: { deck_id: "d" } })
    == Fields([{ key: "updates", value: Many([put("tally", "d", [{ key: "kind", value: Text("click") }, { key: "cards", value: Num("1") }])]) }])

# Control flow: early return, for over a list or a range, var and while.
first_even : List(U64) -> U64
first_even = |xs| {
    for x in xs {
        if x % 2 == 0 {
            return x
        }
    }
    0
}

sum_below : U64 -> U64
sum_below = |n| {
    var $total = 0
    for i in 0..<n {
        $total = $total + i
    }
    $total
}

halvings : U64 -> U64
halvings = |n| {
    var $left = n
    var $steps = 0
    while $left > 1 {
        $left = $left // 2
        $steps = $steps + 1
    }
    $steps
}

# Try and `?`.
add_strs : Str, Str -> Try(U64, [BadNumStr])
add_strs = |a, b| {
    x = U64.from_str(a)?
    y = U64.from_str(b)?
    Ok(x + y)
}

# Patterns.
head_or : List(U64), U64 -> U64
head_or = |xs, fallback|
    match xs {
        [first, ..] => first
        [] => fallback
    }

bump : { a : U64, b : Str } -> { a : U64, b : Str }
bump = |r| { ..r, a: r.a + 1 }

expect first_even([3, 5, 8, 10]) == 8
expect sum_below(4) == 6
expect halvings(9) == 3
expect add_strs("2", "40") == Ok(42)
expect add_strs("2", "x").is_err()
expect head_or([4, 5], 0) == 4
expect head_or([], 9) == 9
expect bump({ a: 1, b: "z" }) == { a: 2, b: "z" }

