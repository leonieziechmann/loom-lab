// Herkunft: neu in der Bachelorarbeit – Messrahmen der Micro-Benchmarks (Abschnitt 6.3).
// Line 3 defines the tracked execution boundary (run.py finds it by this line number); keep it there.
#let tracked-bench(fn, ..args) = fn(..args)

#let get-input(key, default) = {
  if sys.inputs != none and key in sys.inputs {
    let val = sys.inputs.at(key)
    if type(default) == int {
      int(val)
    } else if type(default) == float {
      float(val)
    } else if type(default) == bool {
      val == "true" or val == "1"
    } else {
      val
    }
  } else {
    default
  }
}
