import Unicode

## Text as JavaScript reads it (docs/roc.md#text), for a cell that replaces
## Jessie which normalizes, lowercases or trims: each function is named for the
## JavaScript it answers as, and Unicode.roc holds the engine's own tables.
Text := [].{
    ## `s.normalize("NFD").replace(/\p{M}/gu, "")`: the text without its accents.
    fold : Str -> Str
    fold = |s| if Text.is_ascii(s) s else Text.from_code_points(Text.code_points(s).fold([], |out, c| out.concat(Text.fold_one(c))))

    fold_one : U32 -> List(U32)
    fold_one = |c|
        if c >= 0xAC00 and c <= 0xD7A3 {
            # Hangul syllables decompose by arithmetic, into jamo that are no marks.
            index = c - 0xAC00
            lead = 0x1100 + index // 588
            vowel = 0x1161 + (index % 588) // 28
            trail = index % 28
            if trail == 0 { [lead, vowel] } else { [lead, vowel, 0x11A7 + trail] }
        } else if Text.within(Unicode.marks, c) {
            []
        } else {
            match Text.long(Unicode.fold_long, c) {
                Ok(to) => to
                Err(NotFound) => [Text.mapped(Unicode.fold_from, Unicode.fold_to, c)]
            }
        }

    ## `s.toLowerCase()`, with its final sigma: a Σ that ends a word is ς.
    lower : Str -> Str
    lower = |s| if Text.is_ascii(s) Str.with_ascii_lowercased(s) else {
        cps = Text.code_points(s)
        Text.from_code_points(List.map_with_index(cps, |c, i| Text.lower_at(cps, c, i)).join())
    }

    lower_at : List(U32), U32, U64 -> List(U32)
    lower_at = |cps, c, i|
        if c == 0x3A3 {
            if Text.cased_before(cps, i) and !Text.cased_after(cps, i + 1) { [0x3C2] } else { [0x3C3] }
        } else {
            match Text.long(Unicode.lower_long, c) {
                Ok(to) => to
                Err(NotFound) => [Text.mapped(Unicode.lower_from, Unicode.lower_to, c)]
            }
        }

    ## Whether a cased letter comes before `i`, past any case-ignorable ones.
    cased_before : List(U32), U64 -> Bool
    cased_before = |cps, i|
        if i == 0 {
            Bool.False
        } else {
            match List.get(cps, i - 1) {
                Ok(c) if Text.within(Unicode.case_ignorable, c) => Text.cased_before(cps, i - 1)
                Ok(c) => Text.within(Unicode.cased, c)
                Err(_) => Bool.False
            }
        }

    cased_after : List(U32), U64 -> Bool
    cased_after = |cps, i|
        match List.get(cps, i) {
            Ok(c) if Text.within(Unicode.case_ignorable, c) => Text.cased_after(cps, i + 1)
            Ok(c) => Text.within(Unicode.cased, c)
            Err(_) => Bool.False
        }

    ## JavaScript's `\s`, the white space `trim` and `split(/\s+/)` take.
    is_space : U32 -> Bool
    is_space = |c| Text.within(Unicode.spaces, c)

    ## `s.trim()`.
    trim : Str -> Str
    trim = |s| if Text.is_ascii(s) {
        bytes = Str.to_utf8(s)
        space = |b| b == ' ' or (b >= 0x09 and b <= 0x0D)
        start = Text.first_byte(bytes, 0, space)
        end = Text.last_byte(bytes, List.len(bytes), space)
        if start >= end "" else Str.from_utf8_lossy(List.sublist(bytes, { start, len: end - start }))
    } else {
        cps = Text.code_points(s)
        start = Text.first_index(cps, 0, |c| !Text.is_space(c))
        end = Text.last_end(cps, List.len(cps), |c| !Text.is_space(c))
        if start >= end { "" } else { Text.from_code_points(List.sublist(cps, { start, len: end - start })) }
    }

    ## Whether every byte of `s` is ASCII, where each of these functions is
    ## Roc's own byte-wise one.
    is_ascii : Str -> Bool
    is_ascii = |s| List.all(Str.to_utf8(s), |b| b < 0x80)

    first_byte : List(U8), U64, (U8 -> Bool) -> U64
    first_byte = |bytes, i, skip|
        match List.get(bytes, i) {
            Ok(b) if skip(b) => Text.first_byte(bytes, i + 1, skip)
            _ => i
        }

    last_byte : List(U8), U64, (U8 -> Bool) -> U64
    last_byte = |bytes, end, skip|
        if end == 0 {
            0
        } else {
            match List.get(bytes, end - 1) {
                Ok(b) if skip(b) => Text.last_byte(bytes, end - 1, skip)
                _ => end
            }
        }

    first_index : List(U32), U64, (U32 -> Bool) -> U64
    first_index = |cps, i, keep|
        match List.get(cps, i) {
            Ok(c) if !keep(c) => Text.first_index(cps, i + 1, keep)
            _ => i
        }

    last_end : List(U32), U64, (U32 -> Bool) -> U64
    last_end = |cps, end, keep|
        if end == 0 {
            0
        } else {
            match List.get(cps, end - 1) {
                Ok(c) if !keep(c) => Text.last_end(cps, end - 1, keep)
                _ => end
            }
        }

    ## `s.length`: UTF-16 units.
    units : Str -> U64
    units = |s| if Text.is_ascii(s) Str.count_utf8_bytes(s) else Text.code_points(s).fold(0, |n, c| if c >= 0x10000 { n + 2 } else { n + 1 })

    ## `s.slice(0, n)`, which counts UTF-16 units. A cut through a surrogate
    ## pair leaves its lone half, which crosses back to JavaScript as U+FFFD,
    ## as TextEncoder writes it: so it is U+FFFD here.
    slice : Str, U64 -> Str
    slice = |s, n| if Text.is_ascii(s) Str.from_utf8_lossy(List.take_first(Str.to_utf8(s), n)) else {
        taken = Text.code_points(s).fold({ out: [], units: 0 }, |acc, c| {
            width = if c >= 0x10000 { 2 } else { 1 }
            if acc.units >= n {
                acc
            } else if acc.units + width > n {
                { out: acc.out.append(0xFFFD), units: n }
            } else {
                { out: acc.out.append(c), units: acc.units + width }
            }
        })
        Text.from_code_points(taken.out)
    }

    ## `a < b` and `a > b` between strings: UTF-16 code unit order, in which an
    ## astral code point's surrogates sort below U+E000. That is UTF-8's byte
    ## order but where the first difference is an astral code point's lead byte
    ## (F0 and up) against one of U+E000 to U+FFFF (EE, EF).
    compare : Str, Str -> [Before, Same, After]
    compare = |a, b| Text.compare_bytes(Str.to_utf8(a), Str.to_utf8(b), 0)

    compare_bytes : List(U8), List(U8), U64 -> [Before, Same, After]
    compare_bytes = |a, b, i|
        match (List.get(a, i), List.get(b, i)) {
            (Err(_), Err(_)) => Same
            (Err(_), Ok(_)) => Before
            (Ok(_), Err(_)) => After
            (Ok(x), Ok(y)) =>
                if x == y {
                    Text.compare_bytes(a, b, i + 1)
                } else if x >= 0xF0 and (y == 0xEE or y == 0xEF) {
                    Before
                } else if y >= 0xF0 and (x == 0xEE or x == 0xEF) {
                    After
                } else if x < y {
                    Before
                } else {
                    After
                }
        }

    ## The code points of `s`, which is valid UTF-8.
    code_points : Str -> List(U32)
    code_points = |s| {
        bytes = Str.to_utf8(s)
        Text.decode(bytes, 0, List.with_capacity(List.len(bytes)))
    }

    decode : List(U8), U64, List(U32) -> List(U32)
    decode = |bytes, i, out|
        match List.get(bytes, i) {
            Err(_) => out
            Ok(b0) => {
                at = |k| U8.to_u32(List.get(bytes, i + k).ok_or(0x80)) % 64
                lead = U8.to_u32(b0)
                if lead < 0x80 {
                    Text.decode(bytes, i + 1, out.append(lead))
                } else if lead < 0xE0 {
                    Text.decode(bytes, i + 2, out.append((lead % 32) * 64 + at(1)))
                } else if lead < 0xF0 {
                    Text.decode(bytes, i + 3, out.append((lead % 16) * 4096 + at(1) * 64 + at(2)))
                } else {
                    Text.decode(bytes, i + 4, out.append((lead % 8) * 262144 + at(1) * 4096 + at(2) * 64 + at(3)))
                }
            }
        }

    from_code_points : List(U32) -> Str
    from_code_points = |cps| Str.from_utf8_lossy(cps.fold(List.with_capacity(List.len(cps)), Text.encode))

    encode : List(U8), U32 -> List(U8)
    encode = |out, c| {
        byte = |n| U32.to_u8_wrap(n)
        if c < 0x80 {
            out.append(byte(c))
        } else if c < 0x800 {
            out.concat([byte(0xC0 + c // 64), byte(0x80 + c % 64)])
        } else if c < 0x10000 {
            out.concat([byte(0xE0 + c // 4096), byte(0x80 + (c // 64) % 64), byte(0x80 + c % 64)])
        } else {
            out.concat([byte(0xF0 + c // 262144), byte(0x80 + (c // 4096) % 64), byte(0x80 + (c // 64) % 64), byte(0x80 + c % 64)])
        }
    }

    ## Whether `c` falls in one of the sorted `[start, end]` pairs.
    within : List(U32), U32 -> Bool
    within = |pairs, c| Text.within_from(pairs, c, 0, List.len(pairs) // 2)

    within_from : List(U32), U32, U64, U64 -> Bool
    within_from = |pairs, c, lo, hi|
        if lo >= hi {
            Bool.False
        } else {
            mid = lo + (hi - lo) // 2
            start = List.get(pairs, 2 * mid).ok_or(0)
            end = List.get(pairs, 2 * mid + 1).ok_or(0)
            if c < start { Text.within_from(pairs, c, lo, mid) } else if c > end { Text.within_from(pairs, c, mid + 1, hi) } else { Bool.True }
        }

    ## What sorted `from` maps `c` to in `to`, or `c` itself.
    mapped : List(U32), List(U32), U32 -> U32
    mapped = |from, to, c| Text.mapped_from(from, to, c, 0, List.len(from))

    mapped_from : List(U32), List(U32), U32, U64, U64 -> U32
    mapped_from = |from, to, c, lo, hi|
        if lo >= hi {
            c
        } else {
            mid = lo + (hi - lo) // 2
            key = List.get(from, mid).ok_or(0)
            if c < key { Text.mapped_from(from, to, c, lo, mid) } else if c > key { Text.mapped_from(from, to, c, mid + 1, hi) } else { List.get(to, mid).ok_or(c) }
        }

    long : List({ from : U32, to : List(U32) }), U32 -> Try(List(U32), [NotFound])
    long = |entries, c| List.find_first(entries, |e| e.from == c).map_ok(|e| e.to)
}
