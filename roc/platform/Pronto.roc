Pronto := [].{
    ## A handler or a validation as the terminal calls it: its JSON input,
    ## `{ context, event, params }`, decoded to the type `f` takes and its
    ## answer encoded back. Input that does not decode is a crash naming the
    ## field.
    pure = |f| |json| {
        match Json.parse(json) {
            Ok(value) => Json.to_str(f(value))
            Err(InvalidJson(msg)) => crash "input: ${msg}"
        }
    }

    ## A computation as mecha's compute service calls it: its `reads` and
    ## `queries` declared, `plan` asked for the jobs given the outputs so far,
    ## and `finish` for the sinks.
    computation = |{ reads, queries, plan, finish }| |json| {
        asked = match Json.parse(json) {
            Ok({ op }) => op
            Err(InvalidJson(msg)) => crash "input: ${msg}"
        }
        match asked {
            "declare" => Json.to_str({ reads, queries })
            "plan" =>
                match Json.parse(json) {
                    Ok({ inputs, seed, outputs }) => Json.to_str(plan(inputs, seed, outputs))
                    Err(InvalidJson(msg)) => crash "plan: ${msg}"
                }
            "finish" =>
                match Json.parse(json) {
                    Ok({ inputs, outputs }) => Json.to_str(finish(inputs, outputs))
                    Err(InvalidJson(msg)) => crash "finish: ${msg}"
                }
            _ => crash "a computation is asked declare, plan or finish, not ${asked}"
        }
    }
}
