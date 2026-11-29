# Wire: a binary input format for Roc cells (prototype)

Not wired into `Pronto.pure`. It measures what replacing the JSON boundary
([[roc]]) buys on Snapcards' `delivery_offers`, with the inputs captured from it
in the browser (`offers-inputs.json`).

- `Wire.roc` is a Roc 0.1 format: it implements the parse methods of the
  builtin `Encoding` protocol, so the compiler derives the parser for any cell
  input type, records, lists, dicts and `Try(_, [Missing])` fields included.
  Every container is counted, and every structural byte is ASCII so that the
  input stays a valid `Str` for the host.
- `wire.js` writes it from JavaScript, dropping null and `$` keys as
  `roc/cell.js` does.
- `offers_wire.roc` is `delivery_offers` with `Wire.parse` for its input; its
  answer stays JSON.

To reproduce, put `Wire.roc` and `offers_wire.roc` beside Snapcards' handlers
in a scratch app, run `deno run -A roc.ts <app>`, then
`deno run -A bench.js <app>/shell/handlers/roc-cells.wasm` and `fuzz.js` the
same way.

## Results (Deno, 4 captured inputs of 6–8 KB)

| | JSON | Wire |
| --- | ---: | ---: |
| input bytes | 6,068 / 8,485 | 5,494 / 7,791 |
| JavaScript encode | 22–26 µs | 32 µs |
| Roc call (decode, logic, JSON answer) | 96 µs | 51–54 µs |
| whole call | 102–133 µs | 76–94 µs |
| fuel per call | 25,826 / 28,623 | 15,136 / 15,683 |

`fuzz.js`: 1,000 inputs with strings rewritten (random Unicode included; 905
of them with updates to make) give the same answer both ways, and of 200 with
types broken, the same 16 are refused by both.

What is left: the JavaScript writer is slower than V8's native
`JSON.stringify`, and the answer is still JSON. The Roc decoder now costs
about a quarter of the call.
