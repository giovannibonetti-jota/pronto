platform ""
    requires {} { handle : Str -> Str }
    exposes [Pronto, Text, Value]
    packages {}
    provides { "roc_handle": handle_for_host }
    hosted {}
    targets: {
        inputs_dir: "targets/",
        wasm32: {
            inputs: ["host.wasm", app],
            exports: ["pronto_input", "pronto_call", "pronto_output_ptr", "pronto_output_len"],
        },
    }

import Pronto
import Text
import Value

handle_for_host : Str -> Str
handle_for_host = handle
