# A cell

Part of [Roc 0.1 for a cell author](../roc-language.md). The whole example is [cells.roc](../../roc/idioms/cells.roc), with [Deck.roc](../../roc/idioms/Deck.roc) beside it; how pronto builds and calls it is [Roc cells](../roc.md).

```roc
app [handle] { pf: platform "./platform/main.roc" }

import pf.Pronto
import pf.Value
import Deck

Event : { type : Try(Str, [Missing]), id : Try(Str, [Missing]) }
Rows : { card : Try(List(Deck.Card), [Missing]) }
Input : { context : { rows : Try(Rows, [Missing]) }, event : Try(Event, [Missing]), params : { deck_id : Str } }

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
    ...
}

handle = Pronto.pure(summary)
```

## Input

- Type the input as a record; fields the type does not name are ignored.
- A field the spec says may be absent or `null`, at any depth, is `Try(T, [Missing])`. Type every level that may be absent, `context.rows` included; one that is absent but not typed so crashes the decoder, naming the field.
- A row of unknown columns is a `Value` ([Value](../roc.md#value)): `Value.field(row, "x")` is `Err(Missing)` where JavaScript reads `undefined`.

## Shared types

Two cells that read the same rows share their types. A `.roc` in `shell/handlers` that is not an app is a module every cell there may import:

```roc
Deck := [].{
    Card : { id : Str, deck : Str, front : Str }

    in_deck : List(Card), Str -> List(Card)
    in_deck = |cards, deck| cards.keep_if(|c| c.deck == deck)
}
```

A cell writes `import Deck` and `List(Deck.Card)`. In an app, pronto emits `Rows.roc` this way from the schema (`List(Rows.Flashcard)`), so a schema change is one compile error per use. A migration that renames a column is then an edit to that one module, after which the compiler lists every cell to fix.

## Answer

- An answer of one shape is a record: `{ doubled: n * 2 }`. Its keys are written sorted, which no reader minds.
- An answer whose parts differ in shape, such as updates whose rows differ, is a `pf.Value`: `Fields([{ key: "op", value: Text("put") }, ...])`, `Many([...])`, `Num(n.to_str())`, `Text(s)`, `Null`. Keep a `put(entity, id, row)` helper, as cells.roc does.

## Tests

`expect` at the top level runs under the gate's `roc test`, and a failing one fails the build: write the spec's examples as `expect`s before the code. `dbg x` prints while testing.
