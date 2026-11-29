## A binary input format for cells: every value is a tag byte and its body,
## and every structural byte is ASCII, so the input is still a valid Str.
##   0 null · 1 false · 2 true · 3 number (count, ASCII digits)
##   5 string (count, UTF-8) · 6 list (count, items) · 7 object (count, then key string bodies and values)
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
        } else if tag == 7 {
            n = Wire.count(body)?
            Wire.skip_entries(n.rest, n.value)
        } else {
            Err(BadWire("unknown tag"))
        }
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
        n = Wire.count(Wire.tagged(s, 7, "an object")?)?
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
        n = Wire.count(Wire.tagged(s, 7, "an object")?)?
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
}
