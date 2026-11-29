## How a cell's input and answer cross the wasm boundary (docs/roc.md): every
## value is a tag byte and its body, and every structural byte is ASCII, so the
## bytes are still a valid Str. roc/cell.js writes and reads the other side.
##   0 null · 1 false · 2 true · 3 number (count, ASCII digits)
##   5 string (count, UTF-8) · 6 list (count, items) · 7 object (count, then key string bodies and values)
##   8 object with hidden fields, the null ones and those whose key starts with
##     `$` (the sync layer's bookkeeping on a row): their count, each one's
##     position among all the fields, key and value, then the rest as a 7's
##     body. A record or a dict reads only the rest; a Value reads them all.
## A count is base-64 digits, least significant first: 64 + d continues, d ends.
Wire := [Default].{
    parse : Str -> Try(a, [BadWire(Str)])
        where [a.parser_for : Wire -> ({ bytes : List(U8), at : U64 } -> Try({ value : a, rest : { bytes : List(U8), at : U64 } }, [BadWire(Str)]))]
    parse = |input| {
        Shape : a
        parse_shape = Shape.parser_for(Wire.Default)
        parsed = parse_shape({ bytes: Str.to_utf8(input), at: 0 })?
        Ok(parsed.value)
    }

    byte : { bytes : List(U8), at : U64 } -> Try(U8, [BadWire(Str)])
    byte = |s| List.get(s.bytes, s.at).map_err(|_| BadWire("input ends early"))

    count : { bytes : List(U8), at : U64 } -> Try({ value : U64, rest : { bytes : List(U8), at : U64 } }, [BadWire(Str)])
    count = |s| Wire.count_from(s, 0, 1)

    count_from : { bytes : List(U8), at : U64 }, U64, U64 -> Try({ value : U64, rest : { bytes : List(U8), at : U64 } }, [BadWire(Str)])
    count_from = |s, acc, scale| {
        b = U8.to_u64(Wire.byte(s)?)
        next = { bytes: s.bytes, at: s.at + 1 }
        if b < 64 {
            Ok({ value: acc + b * scale, rest: next })
        } else {
            Wire.count_from(next, acc + (b - 64) * scale, scale * 64)
        }
    }

    tagged : { bytes : List(U8), at : U64 }, U8, Str -> Try({ bytes : List(U8), at : U64 }, [BadWire(Str)])
    tagged = |s, tag, what| if Wire.byte(s)? == tag { Ok({ bytes: s.bytes, at: s.at + 1 }) } else { Err(BadWire("expected ${what}")) }

    text : { bytes : List(U8), at : U64 } -> Try({ value : Str, rest : { bytes : List(U8), at : U64 } }, [BadWire(Str)])
    text = |s| {
        n = Wire.count(s)?
        value = Str.from_utf8(List.sublist(n.rest.bytes, { start: n.rest.at, len: n.value })).map_err(|_| BadWire("bad UTF-8"))?
        Ok({ value, rest: { bytes: n.rest.bytes, at: n.rest.at + n.value } })
    }

    numeral : { bytes : List(U8), at : U64 } -> Try({ value : Str, rest : { bytes : List(U8), at : U64 } }, [BadWire(Str)])
    numeral = |s| Wire.text(Wire.tagged(s, 3, "a number")?)

    skip : { bytes : List(U8), at : U64 } -> Try({ bytes : List(U8), at : U64 }, [BadWire(Str)])
    skip = |s| {
        tag = Wire.byte(s)?
        body = { bytes: s.bytes, at: s.at + 1 }
        if tag <= 2 {
            Ok(body)
        } else if tag == 3 or tag == 5 {
            Ok(Wire.text(body)?.rest)
        } else if tag == 6 {
            n = Wire.count(body)?
            Wire.skip_items(n.rest, n.value, 0)
        } else if tag == 7 or tag == 8 {
            n = Wire.count(Wire.past_hidden(body, tag)?)?
            Wire.skip_entries(n.rest, n.value)
        } else {
            Err(BadWire("unknown tag"))
        }
    }

    ## An object's body past its hidden fields, which only a Value reads.
    past_hidden : { bytes : List(U8), at : U64 }, U8 -> Try({ bytes : List(U8), at : U64 }, [BadWire(Str)])
    past_hidden = |s, tag| if tag == 7 { Ok(s) } else {
        m = Wire.count(s)?
        Wire.skip_hidden(m.rest, m.value)
    }

    skip_hidden : { bytes : List(U8), at : U64 }, U64 -> Try({ bytes : List(U8), at : U64 }, [BadWire(Str)])
    skip_hidden = |s, m| if m == 0 { Ok(s) } else { Wire.skip_hidden(Wire.skip(Wire.text(Wire.count(s)?.rest)?.rest)?, m - 1) }

    ## An object's count of fields that are not hidden, at its entries.
    object : { bytes : List(U8), at : U64 } -> Try({ value : U64, rest : { bytes : List(U8), at : U64 } }, [BadWire(Str)])
    object = |s| {
        tag = Wire.byte(s)?
        if tag == 7 or tag == 8 { Wire.count(Wire.past_hidden({ bytes: s.bytes, at: s.at + 1 }, tag)?) } else { Err(BadWire("expected an object")) }
    }

    skip_items : { bytes : List(U8), at : U64 }, U64, U64 -> Try({ bytes : List(U8), at : U64 }, [BadWire(Str)])
    skip_items = |s, n, _| if n == 0 { Ok(s) } else { Wire.skip_items(Wire.skip(s)?, n - 1, 0) }

    skip_entries : { bytes : List(U8), at : U64 }, U64 -> Try({ bytes : List(U8), at : U64 }, [BadWire(Str)])
    skip_entries = |s, n| if n == 0 { Ok(s) } else { Wire.skip_entries(Wire.skip(Wire.text(s)?.rest)?, n - 1) }

    parse_str : Wire, { bytes : List(U8), at : U64 } -> Try({ value : Str, rest : { bytes : List(U8), at : U64 } }, [BadWire(Str)])
    parse_str = |_, s| Wire.text(Wire.tagged(s, 5, "a string")?)

    parse_bool : Wire, { bytes : List(U8), at : U64 } -> Try({ value : Bool, rest : { bytes : List(U8), at : U64 } }, [BadWire(Str)])
    parse_bool = |_, s| {
        tag = Wire.byte(s)?
        rest = { bytes: s.bytes, at: s.at + 1 }
        if tag == 1 { Ok({ value: Bool.False, rest }) } else if tag == 2 { Ok({ value: Bool.True, rest }) } else { Err(BadWire("expected a boolean")) }
    }

    parse_i32 : Wire, { bytes : List(U8), at : U64 } -> Try({ value : I32, rest : { bytes : List(U8), at : U64 } }, [BadWire(Str)])
    parse_i32 = |_, s| {
        n = Wire.numeral(s)?
        Ok({ value: I32.from_str(n.value).map_err(|_| BadWire("expected an I32"))?, rest: n.rest })
    }

    parse_i64 : Wire, { bytes : List(U8), at : U64 } -> Try({ value : I64, rest : { bytes : List(U8), at : U64 } }, [BadWire(Str)])
    parse_i64 = |_, s| {
        n = Wire.numeral(s)?
        Ok({ value: I64.from_str(n.value).map_err(|_| BadWire("expected an I64"))?, rest: n.rest })
    }

    parse_u64 : Wire, { bytes : List(U8), at : U64 } -> Try({ value : U64, rest : { bytes : List(U8), at : U64 } }, [BadWire(Str)])
    parse_u64 = |_, s| {
        n = Wire.numeral(s)?
        Ok({ value: U64.from_str(n.value).map_err(|_| BadWire("expected a U64"))?, rest: n.rest })
    }

    parse_f64 : Wire, { bytes : List(U8), at : U64 } -> Try({ value : F64, rest : { bytes : List(U8), at : U64 } }, [BadWire(Str)])
    parse_f64 = |_, s| {
        n = Wire.numeral(s)?
        Ok({ value: F64.from_str(n.value).map_err(|_| BadWire("expected an F64"))?, rest: n.rest })
    }

    parse_dec : Wire, { bytes : List(U8), at : U64 } -> Try({ value : Dec, rest : { bytes : List(U8), at : U64 } }, [BadWire(Str)])
    parse_dec = |_, s| {
        n = Wire.numeral(s)?
        Ok({ value: Dec.from_str(n.value).map_err(|_| BadWire("expected a Dec"))?, rest: n.rest })
    }

    parse_list_start : Wire, { bytes : List(U8), at : U64 } -> Try([Counted({ len : U64, rest : { bytes : List(U8), at : U64 } }), Uncounted({ bytes : List(U8), at : U64 })], [BadWire(Str)])
    parse_list_start = |_, s| {
        n = Wire.count(Wire.tagged(s, 6, "a list")?)?
        Ok(Counted({ len: n.value, rest: n.rest }))
    }

    parse_record_start : Wire, { bytes : List(U8), at : U64 } -> Try([Counted({ len : U64, rest : { bytes : List(U8), at : U64 } }), Uncounted({ bytes : List(U8), at : U64 })], [BadWire(Str)])
    parse_record_start = |_, s| {
        n = Wire.object(s)?
        Ok(Counted({ len: n.value, rest: n.rest }))
    }

    parse_record_field = |_, _, s| {
        key = Wire.text(s)?
        Ok(TryField({ name: key.value, rest: key.rest }))
    }

    skip_record_field : Wire, { bytes : List(U8), at : U64 } -> Try({ bytes : List(U8), at : U64 }, [BadWire(Str)])
    skip_record_field = |_, s| Wire.skip(s)

    parse_dict_start : Wire, { bytes : List(U8), at : U64 } -> Try([Counted({ len : U64, rest : { bytes : List(U8), at : U64 } }), Uncounted({ bytes : List(U8), at : U64 })], [BadWire(Str)])
    parse_dict_start = |_, s| {
        n = Wire.object(s)?
        Ok(Counted({ len: n.value, rest: n.rest }))
    }

    parse_key_str : Wire, { bytes : List(U8), at : U64 } -> Try({ value : Str, rest : { bytes : List(U8), at : U64 } }, [BadWire(Str)])
    parse_key_str = |_, s| Wire.text(s)

    parse_dict_after_key : Wire, { bytes : List(U8), at : U64 } -> Try({ bytes : List(U8), at : U64 }, [BadWire(Str)])
    parse_dict_after_key = |_, s| Ok(s)

    ## Every container is counted, so the driver never asks where one ends.
    parse_record_after_field : Wire, { bytes : List(U8), at : U64 } -> Try([Continue({ bytes : List(U8), at : U64 }), Done({ bytes : List(U8), at : U64 })], [BadWire(Str)])
    parse_record_after_field = |_, _| Err(BadWire("a counted object has no separator"))

    parse_dict_next : Wire, { bytes : List(U8), at : U64 } -> Try([Entry({ bytes : List(U8), at : U64 }), Done({ bytes : List(U8), at : U64 })], [BadWire(Str)])
    parse_dict_next = |_, _| Err(BadWire("a counted object has no separator"))

    parse_dict_after_entry : Wire, { bytes : List(U8), at : U64 } -> Try([Continue({ bytes : List(U8), at : U64 }), Done({ bytes : List(U8), at : U64 })], [BadWire(Str)])
    parse_dict_after_entry = |_, _| Err(BadWire("a counted object has no separator"))

    parse_list_next : Wire, { bytes : List(U8), at : U64 } -> Try([Item({ bytes : List(U8), at : U64 }), Done({ bytes : List(U8), at : U64 })], [BadWire(Str)])
    parse_list_next = |_, _| Err(BadWire("a counted list has no separator"))

    parse_list_after_item : Wire, { bytes : List(U8), at : U64 } -> Try([Continue({ bytes : List(U8), at : U64 }), Done({ bytes : List(U8), at : U64 })], [BadWire(Str)])
    parse_list_after_item = |_, _| Err(BadWire("a counted list has no separator"))

    rename_field : Wire, Str -> Str
    rename_field = |_, name| name

    missing_field : Wire, Str -> [BadWire(Str)]
    missing_field = |_, name| BadWire("missing field: ${name}")

    invalid_value : Wire, { bytes : List(U8), at : U64 } -> [BadWire(Str)]
    invalid_value = |_, _| BadWire("invalid value")

    ## A value as Wire, as `Json.to_str` writes JSON: a value that could fail
    ## to encode (a NaN) does not type here.
    to_str : a -> Str
        where [a.encoder_for : Wire -> (a, { out : List(U8) } -> Try({ out : List(U8) }, []))]
    to_str = |value| {
        Shape : a
        encode_shape = Shape.encoder_for(Wire.Default)
        Ok(encoded) = encode_shape(value, { out: List.with_capacity(256) })
        Str.from_utf8_lossy(encoded.out)
    }

    put_count : List(U8), U64 -> List(U8)
    put_count = |out, n| if n < 64 { out.append(U64.to_u8_wrap(n)) } else { Wire.put_count(out.append(U64.to_u8_wrap(64 + n % 64)), n // 64) }

    put_text : List(U8), Str -> List(U8)
    put_text = |out, str| {
        bytes = Str.to_utf8(str)
        Wire.put_count(out, List.len(bytes)).concat(bytes)
    }

    numeric : { out : List(U8) }, Str -> Try({ out : List(U8) }, _never_fails)
    numeric = |s, digits| Ok({ out: Wire.put_text(s.out.append(3), digits) })

    encode_str : Str, { out : List(U8) } -> Try({ out : List(U8) }, _never_fails)
    encode_str = |value, s| Ok({ out: Wire.put_text(s.out.append(5), value) })

    encode_bool : Bool, { out : List(U8) } -> Try({ out : List(U8) }, _never_fails)
    encode_bool = |value, s| Ok({ out: s.out.append(if value 2 else 1) })

    encode_null : { out : List(U8) } -> Try({ out : List(U8) }, _never_fails)
    encode_null = |s| Ok({ out: s.out.append(0) })

    encode_u8 : U8, { out : List(U8) } -> Try({ out : List(U8) }, _never_fails)
    encode_u8 = |value, s| Wire.numeric(s, U8.to_str(value))

    encode_i32 : I32, { out : List(U8) } -> Try({ out : List(U8) }, _never_fails)
    encode_i32 = |value, s| Wire.numeric(s, I32.to_str(value))

    encode_u32 : U32, { out : List(U8) } -> Try({ out : List(U8) }, _never_fails)
    encode_u32 = |value, s| Wire.numeric(s, U32.to_str(value))

    encode_i64 : I64, { out : List(U8) } -> Try({ out : List(U8) }, _never_fails)
    encode_i64 = |value, s| Wire.numeric(s, I64.to_str(value))

    encode_u64 : U64, { out : List(U8) } -> Try({ out : List(U8) }, _never_fails)
    encode_u64 = |value, s| Wire.numeric(s, U64.to_str(value))

    encode_dec : Dec, { out : List(U8) } -> Try({ out : List(U8) }, _never_fails)
    encode_dec = |value, s| Wire.numeric(s, Dec.to_str(value))

    encode_f64 : F64, { out : List(U8) } -> Try({ out : List(U8) }, [Infinity, NaN, NegativeInfinity])
    encode_f64 = |value, s|
        if F64.is_nan(value) {
            Err(NaN)
        } else if F64.is_infinite(value) {
            if value < 0 { Err(NegativeInfinity) } else { Err(Infinity) }
        } else {
            Wire.numeric(s, F64.to_str(value))
        }

    ## A record's count is a bound: its derived encoder writes no field that is
    ## `Err(Missing)`. So the count takes the bound's width, filled in after.
    encode_record : { out : List(U8) }, U64, ({ out : List(U8), fields : U64 }, ({ out : List(U8), fields : U64 }, Str, ({ out : List(U8) } -> Try({ out : List(U8) }, err)) -> Try({ out : List(U8), fields : U64 }, err)) -> Try({ out : List(U8), fields : U64 }, err)) -> Try({ out : List(U8) }, err)
    encode_record = |s, n, write_fields| {
        opened = s.out.append(7)
        at = List.len(opened)
        reserved = Wire.count_width(n)
        written = write_fields(
            { out: List.concat(opened, List.repeat(0, reserved)), fields: 0 },
            |f, name, write_value| {
                value = write_value({ out: Wire.put_text(f.out, name) })?
                Ok({ out: value.out, fields: f.fields + 1 })
            },
        )?
        Ok({ out: Wire.set_count(written.out, at, written.fields, reserved) })
    }

    count_width : U64 -> U64
    count_width = |n| if n < 64 { 1 } else { 1 + Wire.count_width(n // 64) }

    ## `n` in `left` digits from `at`, all but the last continuing with 64.
    set_count : List(U8), U64, U64, U64 -> List(U8)
    set_count = |out, at, n, left| {
        digit = U64.to_u8_wrap(n % 64)
        b = if left == 1 { digit } else { 64 + digit }
        set = match List.set(out, at, b) {
            Ok(list) => list
            Err(OutOfBounds) => crash "Wire.set_count writes inside the digits it reserved"
        }
        if left == 1 { set } else { Wire.set_count(set, at + 1, n // 64, left - 1) }
    }

    ## A list's, a dict's and a tag's counts are exact.
    encode_list : { out : List(U8) }, U64, ({ out : List(U8) }, ({ out : List(U8) }, ({ out : List(U8) } -> Try({ out : List(U8) }, err)) -> Try({ out : List(U8) }, err)) -> Try({ out : List(U8) }, err)) -> Try({ out : List(U8) }, err)
    encode_list = |s, n, write_items|
        write_items({ out: Wire.put_count(s.out.append(6), n) }, |i, write_value| write_value(i))

    encode_tuple : { out : List(U8) }, U64, ({ out : List(U8) }, ({ out : List(U8) }, ({ out : List(U8) } -> Try({ out : List(U8) }, err)) -> Try({ out : List(U8) }, err)) -> Try({ out : List(U8) }, err)) -> Try({ out : List(U8) }, err)
    encode_tuple = |s, n, write_items| Wire.encode_list(s, n, write_items)

    encode_dict : { out : List(U8) }, U64, ({ out : List(U8) }, ({ out : List(U8) }, ({ out : List(U8) } -> Try({ out : List(U8) }, err)), ({ out : List(U8) } -> Try({ out : List(U8) }, err)) -> Try({ out : List(U8) }, err)) -> Try({ out : List(U8) }, err)) -> Try({ out : List(U8) }, err)
    encode_dict = |s, n, write_entries|
        write_entries({ out: Wire.put_count(s.out.append(7), n) }, |e, write_key, write_value| write_value(write_key(e)?))

    ## An object's key is a string body with no tag.
    encode_key_str : Wire, Str, { out : List(U8) } -> Try({ out : List(U8) }, _never_fails)
    encode_key_str = |_, key, s| Ok({ out: Wire.put_text(s.out, key) })

    ## As JSON writes a tag: a bare one as its name, one with payloads as an
    ## object of one key whose value is the payload, or the list of them.
    encode_tag : { out : List(U8) }, Str, U64, ({ out : List(U8) }, ({ out : List(U8) }, ({ out : List(U8) } -> Try({ out : List(U8) }, err)) -> Try({ out : List(U8) }, err)) -> Try({ out : List(U8) }, err)) -> Try({ out : List(U8) }, err)
    encode_tag = |s, tag, n, write_payloads| {
        if n == 0 {
            Ok({ out: Wire.put_text(s.out.append(5), tag) })
        } else {
            keyed = Wire.put_text(Wire.put_count(s.out.append(7), 1), tag)
            opened = if n == 1 { keyed } else { Wire.put_count(keyed.append(6), n) }
            write_payloads({ out: opened }, |p, write_value| write_value(p))
        }
    }
}
