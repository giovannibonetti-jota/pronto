## Types and helpers several cells share: a .roc in shell/handlers that is not
## an app. A cell writes `import Deck` and `Deck.Card`.
Deck := [].{
    Card : { id : Str, deck : Str, front : Str }

    in_deck : List(Card), Str -> List(Card)
    in_deck = |cards, deck| cards.keep_if(|c| c.deck == deck)
}
