app [handle] { pf: platform "./platform/main.roc" }

import pf.Pronto
import pf.Text

# The cell, control flow and patterns of docs/roc-language: roc.test.ts builds
# this directory, so `roc check` and each `expect` run on every change.

## Only the input is annotated: the decoder needs its shape, and inference
## alone cannot give it (a method such as ok_or does not fix a type). `_`
## leaves a row's columns to inference from their use; an absent or null field
## is Err(Missing) when typed Try(_, [Missing]).
summary : {
    context : { rows : Try({ card : Try(List(_), [Missing]) }, [Missing]) },
    event : Try({ type : Try(Str, [Missing]) }, [Missing]),
    params : { deck_id : Str },
} -> _
summary = |{ context, event, params }| {
    kind = match event {
        Ok(e) => e.type.ok_or("")
        Err(Missing) => ""
    }
    if kind != "click" {
        return { updates: [] }
    }
    rows = context.rows.ok_or({ card: Err(Missing) })
    cards = rows.card.ok_or([]).keep_if(|c| c.deck == params.deck_id)
    fronts = cards.map(|c| c.front).sort_with(Text.compare)
    { updates: [Pronto.put("tally", params.deck_id, { kind, cards: cards.len(), first: fronts.first().ok_or("") })] }
}

handle = Pronto.pure(summary)

expect summary({ context: { rows: Err(Missing) }, event: Err(Missing), params: { deck_id: "d" } }) == { updates: [] }

# Control flow: early return, for over a list or a range, var and while.
first_even = |xs| {
    for x in xs {
        if x % 2 == 0 {
            return x
        }
    }
    0
}

sum_below = |n| {
    var $total = 0
    for i in 0..<n {
        $total = $total + i
    }
    $total
}

halvings = |n| {
    var $left = n
    var $steps = 0.U64
    while $left > 1 {
        $left = $left // 2
        $steps = $steps + 1
    }
    $steps
}

# Try and `?`.
add_strs = |a, b| {
    x = U64.from_str(a)?
    y = U64.from_str(b)?
    Ok(x + y)
}

# Patterns.
head_or = |xs, fallback|
    match xs {
        [first, ..] => first
        [] => fallback
    }

bump = |r| { ..r, a: r.a + 1 }

expect first_even([3, 5, 8, 10]) == 8
expect sum_below(4) == 6
expect halvings(9) == 3
expect add_strs("2", "40") == Ok(42)
expect add_strs("2", "x").is_err()
expect head_or([4, 5], 0) == 4
expect head_or([], 9) == 9
expect bump({ a: 1, b: "z" }) == { a: 2, b: "z" }
