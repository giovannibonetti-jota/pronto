import Wire

Pronto := [].{
    ## A handler or a validation as the terminal calls it: its input,
    ## `{ context, event, params }`, read from Wire to the type `f` takes and
    ## its answer written back in Wire. Input that does not decode is a crash
    ## naming the field.
    pure = |f| |input| {
        match Wire.parse(input) {
            Ok(value) => Wire.to_str(f(value))
            Err(BadWire(msg)) => crash "input: ${msg}"
        }
    }

    ## A computation as mecha's compute service calls it: its `reads` and
    ## `queries` declared, `plan` asked for the jobs given the outputs so far,
    ## and `finish` for the sinks.
    computation = |{ reads, queries, plan, finish }| |input| {
        asked = match Wire.parse(input) {
            Ok({ op }) => op
            Err(BadWire(msg)) => crash "input: ${msg}"
        }
        match asked {
            "declare" => Wire.to_str({ reads, queries })
            "plan" =>
                match Wire.parse(input) {
                    Ok({ inputs, seed, outputs }) => Wire.to_str(plan(inputs, seed, outputs))
                    Err(BadWire(msg)) => crash "plan: ${msg}"
                }
            "finish" =>
                match Wire.parse(input) {
                    Ok({ inputs, outputs }) => Wire.to_str(finish(inputs, outputs))
                    Err(BadWire(msg)) => crash "finish: ${msg}"
                }
            _ => crash "a computation is asked declare, plan or finish, not ${asked}"
        }
    }
}
