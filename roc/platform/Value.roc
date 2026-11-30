import Wire

## A value of any shape, as JavaScript holds it: for a cell that reads a row
## or a parameter whose columns it does not know (docs/roc.md#value). A number
## is the text JavaScript's `String` gives it, so two numbers are equal when
## JavaScript's `===` says so. An object keeps its fields' order, null ones
## included.
Value := [Null, Bool(Bool), Num(Str), Text(Str), Many(List(Value)), Fields(List({ key : Str, value : Value }))].{
    parser_for : Wire -> ({ bytes : List(U8), at : U64 } -> Try({ value : Value, rest : { bytes : List(U8), at : U64 } }, [BadWire(Str)]))
    parser_for = |_| |s| Value.read(s)

    encoder_for : Wire -> (Value, { out : List(U8) } -> Try({ out : List(U8) }, _never_fails))
    encoder_for = |_| |value, s| Ok({ out: Value.write(s.out, value) })

    ## Anything a cell could answer, as a Value, by way of its Wire: a list
    ## whose items differ in shape, such as updates whose rows differ, is a
    ## list of these. A record's keys come out sorted.
    of : a -> Value
        where [a.encoder_for : Wire -> (a, { out : List(U8) } -> Try({ out : List(U8) }, []))]
    of = |x|
        match Wire.parse(Wire.to_str(x)) {
            Ok(value) => value
            Err(BadWire(msg)) => crash "Value.of: ${msg}"
        }

    read : { bytes : List(U8), at : U64 } -> Try({ value : Value, rest : { bytes : List(U8), at : U64 } }, [BadWire(Str)])
    read = |s| {
        tag = Wire.byte(s)?
        body = { bytes: s.bytes, at: s.at + 1 }
        if tag == 0 {
            Ok({ value: Null, rest: body })
        } else if tag == 1 or tag == 2 {
            Ok({ value: Bool(tag == 2), rest: body })
        } else if tag == 3 {
            n = Wire.text(body)?
            Ok({ value: Num(n.value), rest: n.rest })
        } else if tag == 5 {
            t = Wire.text(body)?
            Ok({ value: Text(t.value), rest: t.rest })
        } else if tag == 6 {
            n = Wire.count(body)?
            items = Value.read_items(n.rest, n.value, List.with_capacity(n.value))?
            Ok({ value: Many(items.value), rest: items.rest })
        } else if tag == 7 {
            n = Wire.count(body)?
            fields = Value.read_fields(n.rest, n.value, [], List.with_capacity(n.value))?
            Ok({ value: Fields(fields.value), rest: fields.rest })
        } else if tag == 8 {
            m = Wire.count(body)?
            hidden = Value.read_hidden(m.rest, m.value, List.with_capacity(m.value))?
            n = Wire.count(hidden.rest)?
            fields = Value.read_fields(n.rest, n.value, hidden.value, List.with_capacity(n.value + m.value))?
            Ok({ value: Fields(fields.value), rest: fields.rest })
        } else {
            Err(BadWire("unknown tag"))
        }
    }

    read_items : { bytes : List(U8), at : U64 }, U64, List(Value) -> Try({ value : List(Value), rest : { bytes : List(U8), at : U64 } }, [BadWire(Str)])
    read_items = |s, n, acc| if n == 0 { Ok({ value: acc, rest: s }) } else {
        item = Value.read(s)?
        Value.read_items(item.rest, n - 1, acc.append(item.value))
    }

    read_hidden : { bytes : List(U8), at : U64 }, U64, List({ at : U64, key : Str, value : Value }) -> Try({ value : List({ at : U64, key : Str, value : Value }), rest : { bytes : List(U8), at : U64 } }, [BadWire(Str)])
    read_hidden = |s, m, acc| if m == 0 { Ok({ value: acc, rest: s }) } else {
        position = Wire.count(s)?
        key = Wire.text(position.rest)?
        value = Value.read(key.rest)?
        Value.read_hidden(value.rest, m - 1, acc.append({ at: position.value, key: key.value, value: value.value }))
    }

    ## The `n` fields at `s`, with the hidden ones put back where they stood.
    read_fields : { bytes : List(U8), at : U64 }, U64, List({ at : U64, key : Str, value : Value }), List({ key : Str, value : Value }) -> Try({ value : List({ key : Str, value : Value }), rest : { bytes : List(U8), at : U64 } }, [BadWire(Str)])
    read_fields = |s, n, hidden, acc|
        match List.first(hidden) {
            Ok(h) if h.at == List.len(acc) => Value.read_fields(s, n, List.drop_first(hidden, 1), acc.append({ key: h.key, value: h.value }))
            _ =>
                if n == 0 {
                    Ok({ value: acc, rest: s })
                } else {
                    key = Wire.text(s)?
                    value = Value.read(key.rest)?
                    Value.read_fields(value.rest, n - 1, hidden, acc.append({ key: key.value, value: value.value }))
                }
        }

    write : List(U8), Value -> List(U8)
    write = |out, value|
        match value {
            Null => out.append(0)
            Bool(b) => out.append(if b 2 else 1)
            Num(n) => Wire.put_text(out.append(3), n)
            Text(t) => Wire.put_text(out.append(5), t)
            Many(items) => items.fold(Wire.put_count(out.append(6), List.len(items)), Value.write)
            Fields(fields) => fields.fold(Wire.put_count(out.append(7), List.len(fields)), |o, f| Value.write(Wire.put_text(o, f.key), f.value))
        }

    ## JavaScript's `===` for scalars, and the same shape all through for the
    ## rest: what a cell compares a column with.
    is_eq : Value, Value -> Bool
    is_eq = |a, b|
        match (a, b) {
            (Null, Null) => Bool.True
            (Bool(x), Bool(y)) => x == y
            (Num(x), Num(y)) => x == y
            (Text(x), Text(y)) => x == y
            (Many(xs), Many(ys)) => List.len(xs) == List.len(ys) and List.map2(xs, ys, Value.is_eq).all(|equal| equal)
            (Fields(xs), Fields(ys)) => List.len(xs) == List.len(ys) and List.map2(xs, ys, |x, y| x.key == y.key and Value.is_eq(x.value, y.value)).all(|equal| equal)
            _ => Bool.False
        }

    ## The field `key` of an object, Err(Missing) where JavaScript reads
    ## `undefined`; a null field is Ok(Null).
    field : Value, Str -> Try(Value, [Missing])
    field = |value, key|
        match value {
            Fields(fields) => List.find_first(fields, |f| f.key == key).map_ok(|f| f.value).map_err(|_| Missing)
            _ => Err(Missing)
        }

    ## JavaScript's `value.key`: Err(Missing) where it reads `undefined`, and a
    ## crash, as its TypeError, on null.
    dot : Value, Str -> Try(Value, [Missing])
    dot = |value, key|
        match value {
            Null => crash "Cannot read properties of null (reading '${key}')"
            _ => Value.field(value, key)
        }

    ## JavaScript's `a === b`: two objects or two arrays are never the same
    ## here, since a cell never holds one value twice.
    same : Try(Value, [Missing]), Try(Value, [Missing]) -> Bool
    same = |a, b|
        match (a, b) {
            (Err(Missing), Err(Missing)) => Bool.True
            (Ok(Null), Ok(Null)) => Bool.True
            (Ok(Bool(x)), Ok(Bool(y))) => x == y
            (Ok(Num(x)), Ok(Num(y))) => x == y
            (Ok(Text(x)), Ok(Text(y))) => x == y
            _ => Bool.False
        }

    ## JavaScript's `String(value)`, `undefined` included.
    string_of : Try(Value, [Missing]) -> Str
    string_of = |value|
        match value {
            Ok(v) => Value.js_string(v)
            Err(Missing) => "undefined"
        }

    ## JavaScript's `String(value ?? "")`.
    string_or_empty : Try(Value, [Missing]) -> Str
    string_or_empty = |value|
        match value {
            Ok(Null) | Err(Missing) => ""
            Ok(v) => Value.js_string(v)
        }

    ## The string a string method is called on: anything else is the
    ## TypeError JavaScript throws there.
    text : Try(Value, [Missing]), Str -> Str
    text = |value, method|
        match value {
            Ok(Text(t)) => t
            _ => crash "${method} is not a function"
        }

    ## JavaScript's `key in value`.
    contains : Value, Str -> Bool
    contains = |value, key| Value.field(value, key).is_ok()

    ## `{ ...value, [key]: to }`: a field already there keeps its place.
    set : Value, Str, Value -> Value
    set = |value, key, to|
        match value {
            Fields(fields) =>
                if List.any(fields, |f| f.key == key) {
                    Fields(fields.map(|f| if f.key == key { key, value: to } else f))
                } else {
                    Fields(fields.append({ key, value: to }))
                }
            _ => Fields([{ key, value: to }])
        }

    ## JavaScript's truthiness.
    truthy : Value -> Bool
    truthy = |value|
        match value {
            Null => Bool.False
            Bool(b) => b
            Num(n) => n != "0"
            Text(t) => t != ""
            _ => Bool.True
        }

    ## The field `key` of an object, or Null: JavaScript's `value?.[key] ?? null`.
    get : Value, Str -> Value
    get = |value, key|
        match value {
            Fields(fields) =>
                match List.find_first(fields, |f| f.key == key) {
                    Ok(f) => f.value
                    Err(NotFound) => Null
                }
            _ => Null
        }

    ## JavaScript's `String(value)`.
    js_string : Value -> Str
    js_string = |value|
        match value {
            Null => "null"
            Bool(b) => if b "true" else "false"
            Num(n) => n
            Text(t) => t
            Many(items) => Str.join_with(items.map(|i| match i { Null => "", _ => Value.js_string(i) }), ",")
            Fields(_) => "[object Object]"
        }

    ## JavaScript's `JSON.stringify(value)`.
    json : Value -> Str
    json = |value| Str.from_utf8_lossy(Value.json_into([], value))

    json_into : List(U8), Value -> List(U8)
    json_into = |out, value|
        match value {
            Null => out.concat(Str.to_utf8("null"))
            Bool(b) => out.concat(Str.to_utf8(if b "true" else "false"))
            Num(n) => out.concat(Str.to_utf8(n))
            Text(t) => Value.quoted(out, t)
            Many(items) => {
                inner = items.fold({ out: out.append('['), first: Bool.True }, |acc, i| { out: Value.json_into(if acc.first acc.out else acc.out.append(','), i), first: Bool.False })
                inner.out.append(']')
            }
            Fields(fields) => {
                inner = fields.fold({ out: out.append('{'), first: Bool.True }, |acc, f| { out: Value.json_into(Value.quoted(if acc.first acc.out else acc.out.append(','), f.key).append(':'), f.value), first: Bool.False })
                inner.out.append('}')
            }
        }

    ## A JSON string as JSON.stringify writes it: only `"`, `\` and the
    ## controls below space escaped.
    quoted : List(U8), Str -> List(U8)
    quoted = |out, str| Str.to_utf8(str).fold(out.append('"'), Value.escaped).append('"')

    escaped : List(U8), U8 -> List(U8)
    escaped = |out, b|
        if b == '"' { out.concat(['\\', '"']) }
        else if b == '\\' { out.concat(['\\', '\\']) }
        else if b == 8 { out.concat(['\\', 'b']) }
        else if b == 9 { out.concat(['\\', 't']) }
        else if b == 10 { out.concat(['\\', 'n']) }
        else if b == 12 { out.concat(['\\', 'f']) }
        else if b == 13 { out.concat(['\\', 'r']) }
        else if b < 32 { out.concat(['\\', 'u', '0', '0', Value.hex(b // 16), Value.hex(b % 16)]) }
        else { out.append(b) }

    hex : U8 -> U8
    hex = |d| if d < 10 { '0' + d } else { 'a' + d - 10 }
}
