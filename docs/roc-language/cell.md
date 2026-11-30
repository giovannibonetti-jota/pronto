# A cell

Part of [Roc 0.1 for a cell author](../roc-language.md). The whole example is [cells.roc](../../roc/idioms/cells.roc); how pronto builds and calls it is [Roc cells](../roc.md).

```roc
app [handle] { pf: platform "./platform/main.roc" }

import pf.Pronto
import pf.Text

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
```

## Types: inferred, except the input

Roc infers every type. Write no annotation on helpers, locals or the answer (`-> _`); an annotation there is only more to keep right.

The handler's input is the one place to annotate, because `Pronto.pure` derives its decoder from that type and a method call such as `ok_or` does not pin one down:

- Name every field the cell reads; fields the type leaves out are ignored.
- A field the spec says may be absent or `null`, at any depth, is `Try(T, [Missing])`. Type every level that may be absent, `context.rows` included; one that is absent but not typed so crashes the decoder, naming the field.
- A list of rows is `List(_)`: the columns are inferred from what the cell reads (`c.deck`, `c.front`). Give a column's type only where use does not fix it, such as a number that only meets literals (it would be a decimal).
- `_` is not allowed in a type alias (`Input : ...`), so write the shape inline in the annotation.
- A row of unknown columns is a `Value` ([Value](../roc.md#value)): `Value.field(row, "x")` is `Err(Missing)` where JavaScript reads `undefined`.

In an app, pronto emits `Rows.roc` from the schema; `List(Rows.Flashcard)` there makes a renamed column one compile error per cell that reads it.

## Answer

- An answer is a record or list as it would be in JavaScript: `{ updates: [] }`, `{ doubled: n * 2 }`. Its keys are written sorted, which no reader minds.
- `Pronto.put(entity, id, row)` is JavaScript's `{ op: "put", entity, id, row }` for any record `row`, so updates whose rows differ share one list.
- `Value.of(x)` turns any other answer part into a `Value`, for a list whose items differ in shape.

## Tests

`expect` at the top level runs under the gate's `roc test`, and a failing one fails the build: write the spec's examples as `expect`s before the code. `dbg x` prints while testing.
