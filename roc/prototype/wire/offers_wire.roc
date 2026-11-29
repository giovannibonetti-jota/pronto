app [handle] { pf: platform "./platform/main.roc" }

import pf.Pronto
import Delivery
import Wire
import Rows

Answer : { kind : Str, q : Str, p0 : Str, p1 : Try(Str, [Missing]), p2 : Try(Str, [Missing]), p3 : Try(Str, [Missing]), p4 : Try(Str, [Missing]) }

Draft : Rows.DeliveryDraft

Input : {
    context : {
        rows : {
            delivery_draft : Try(List(Draft), [Missing]),
            place_answer : Try(List(Answer), [Missing]),
            place_suggestion : Try(List(Dict(Str, Str)), [Missing]),
        },
    },
    event : { type : Str },
}

agree_metres : F64
agree_metres = 50

## JavaScript's Number of a column: blank is 0, anything else unparsed is no number.
number : Str -> Try(F64, [NaN])
number = |s| if Str.trim(s) == "" { Ok(0) } else { F64.from_str(Str.trim(s)).map_err(|_| NaN) }

metres : { lat : F64, lon : F64 }, { lat : F64, lon : F64 } -> F64
metres = |a, b| {
    rad : F64
    rad = 3.141592653589793 / 180
    d_lat = (b.lat - a.lat) * rad
    d_lon = (b.lon - a.lon) * rad
    s_lat = F64.sin(d_lat / 2)
    s_lon = F64.sin(d_lon / 2)
    h = s_lat * s_lat + F64.cos(a.lat * rad) * F64.cos(b.lat * rad) * s_lon * s_lon
    2 * 6371000 * F64.asin(F64.sqrt(h))
}

## Whether the place lies farther than agree_metres from the pin; a column
## that is no number agrees, as NaN compares in JavaScript.
far : Dict(Str, Str), Draft -> Bool
far = |placed, draft| {
    match (number(Delivery.field(placed, "latitude")), number(Delivery.field(placed, "longitude")), number(draft.pin_latitude), number(draft.pin_longitude)) {
        (Ok(lat), Ok(lon), Ok(pin_lat), Ok(pin_lon)) => metres({ lat, lon }, { lat: pin_lat, lon: pin_lon }) > agree_metres
        _ => Bool.False
    }
}

norm : Str -> Str
norm = |v| Str.join_with(Str.split_on(Str.with_ascii_lowercased(v), " ").keep_if(|w| w != ""), " ")

## The street near the pin often comes without a number, and then it agrees
## with any number on that street in the fields.
same_street : Str, Str -> Bool
same_street = |near, fields| {
    a = norm(near)
    b = norm(fields)
    a == b or (a != "" and (Str.starts_with(b, "${a},") or Str.starts_with(b, "${a} ")))
}

first_place : List(Answer), Str, Str -> Try(Dict(Str, Str), [NotFound])
first_place = |answers, kind, q|
    match List.find_first(answers, |a| a.kind == kind and a.q == q) {
        Ok(answer) if answer.p0 != "" => Ok(Delivery.place_of(answer.p0))
        _ => Err(NotFound)
    }

same : Dict(Str, Str), Dict(Str, Str) -> Bool
same = |a, b| List.all(Delivery.fields, |f| Dict.get(a, f) == Dict.get(b, f))

places_of : Answer -> List(Dict(Str, Str))
places_of = |answer| [answer.p0, answer.p1.ok_or(""), answer.p2.ok_or(""), answer.p3.ok_or(""), answer.p4.ok_or("")].keep_if(|p| p != "").map(Delivery.place_of)

## The fold that keeps the two reconciling offers true to the draft: `pin`,
## the street the memo found near the pin, and `address`, where the memo
## placed the postal fields, each offered only where the two disagree; and the
## search list kept to the search the draft asks.
offers : Input -> { updates : List(Delivery.Update) }
offers = |{ context, event }| {
    none = { updates: [] }
    if event.type != "mutation" {
        return none
    }
    draft = match List.first(context.rows.delivery_draft.ok_or([])) {
        Ok(d) => d
        Err(_) => return none
    }
    answers = context.rows.place_answer.ok_or([])
    rows = context.rows.place_suggestion.ok_or([])
    shown = |id| List.find_last(rows, |s| Dict.get(s, "id") == Ok(id))
    want_pin = if draft.pin_q == "" { Err(NotFound) } else {
        match first_place(answers, "reverse", draft.pin_q) {
            Ok(near) if Delivery.field(near, "line1") != "" and !same_street(Delivery.field(near, "line1"), draft.line1) => Ok(near)
            _ => Err(NotFound)
        }
    }
    want_address = if draft.address_q == "" { Err(NotFound) } else {
        match first_place(answers, "address", draft.address_q) {
            Ok(placed) if draft.pin_latitude == "" or far(placed, draft) => Ok(placed)
            _ => Err(NotFound)
        }
    }
    search_answer = if draft.search_q == "" { Err(NotFound) } else { List.find_first(answers, |a| a.kind == "search" and a.q == draft.search_q) }
    search_updates = match search_answer {
        Ok(answer) => {
            places = places_of(answer)
            List.join(List.map_with_index(Delivery.search, |id, i|
                match (List.get(places, i), shown(id)) {
                    (Ok(place), Ok(s)) if Dict.get(s, "q") == Ok(draft.search_q) and same(s, place) => []
                    (Ok(place), _) => [Delivery.put("place_suggestion", id, place.insert("q", draft.search_q))]
                    (Err(_), Ok(_)) => [Delivery.delete("place_suggestion", id)]
                    (Err(_), Err(_)) => []
                }))
        }
        Err(_) =>
            rows
                .keep_if(|s| List.contains(Delivery.search, Delivery.field(s, "id")) and Dict.get(s, "q") != Ok(draft.search_q))
                .map(|s| Delivery.delete("place_suggestion", Delivery.field(s, "id")))
    }
    reconcile = |id, want|
        match (want, shown(id)) {
            (Ok(w), Ok(s)) if same(s, w) => []
            (Ok(w), _) => [Delivery.put("place_suggestion", id, w)]
            (Err(_), Ok(_)) => [Delivery.delete("place_suggestion", id)]
            (Err(_), Err(_)) => []
        }
    { updates: search_updates.concat(reconcile("pin", want_pin)).concat(reconcile("address", want_address)) }
}

handle = |input| match Wire.parse(input) {
    Ok(value) => Json.to_str(offers(value))
    Err(BadWire(msg)) => crash "input: ${msg}"
}

expect same_street("Rua Augusta", "rua augusta, 1508")
expect !same_street("Rua Haddock Lobo, 595", "Rua Augusta, 1508")
expect metres({ lat: 0, lon: 0 }, { lat: 0, lon: 0.001 }) > 100
