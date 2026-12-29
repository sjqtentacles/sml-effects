# sml-effects

[![CI](https://github.com/sjqtentacles/sml-effects/actions/workflows/ci.yml/badge.svg)](https://github.com/sjqtentacles/sml-effects/actions/workflows/ci.yml)

A small **algebraic-effects** system in pure Standard ML — State, Reader,
Writer, Exception and Nondeterminism as composable effect **handlers** over a
free-monad command tree.

No dependencies, no FFI, no threads, no clock, no randomness: the same inputs
always produce the same outputs under **MLton** and **Poly/ML**.

## The free-monad / handler approach

A computation `'a comp` is a *tree of effect operations* terminating in a
`pure` value:

```sml
datatype 'a comp =
    Pure   of 'a
  | Get    of int -> 'a comp              (* State *)
  | Put    of int * (unit -> 'a comp)
  | Ask    of int -> 'a comp              (* Reader *)
  | Tell   of string * (unit -> 'a comp)  (* Writer *)
  | Throw  of string                      (* Exception *)
  | Choose of 'a comp * 'a comp           (* Nondeterminism *)
  | Fail                                  (* chooseList [] *)
```

`bind` grafts a continuation onto every leaf, so building a program never
*performs* anything — it just grows the tree. A **handler** is a structural
recursion that interprets the operation(s) it understands and *forwards* the
rest by rebuilding the node, eliminating one effect at a time. Stacking
handlers and finishing with `run` extracts a value:

```sml
run (runWriter (runState 0 program))    (* peel State, then Writer, then extract *)
```

Because each handler forwards the effects it does not handle, the **order** in
which you stack them is meaningful — for instance, whether mutable state set
before a `throw` survives the exception depends on which of `runState` /
`runExcept` is on the inside (see the demo).

`runNondet` is the exception to forwarding: it treats a `throw` as a branch
with no result and drops the message. To keep the message, either put
`runExcept` inside it, which records one outcome per branch, or use
`runNondetThrow` inside `runExcept`, which turns any `throw` into a failure of
the whole search and prunes only on `chooseList []`.

> This is the CPS/free emulation of effects: there is no native `effect`
> keyword or delimited-continuation primitive in SML, so the continuation is
> reified explicitly as the function stored in each operation node. To stay
> dual-compiler safe, the operations use fixed payloads (`int` state, `int`
> reader env, `string` writer log) while the result type `'a` stays
> polymorphic.

## API

```sml
structure Effects : sig
  type 'a comp
  datatype 'a outcome = Success of 'a | Failure of string
  exception Unhandled

  (* monadic core *)
  val pure : 'a -> 'a comp
  val bind : 'a comp -> ('a -> 'b comp) -> 'b comp
  val >>=  : 'a comp * ('a -> 'b comp) -> 'b comp
  val map  : ('a -> 'b) -> 'a comp -> 'b comp
  val seq  : 'a comp list -> 'a list comp

  (* operations *)
  val get        : int comp
  val put        : int -> unit comp
  val modify     : (int -> int) -> unit comp
  val ask        : int comp
  val tell       : string -> unit comp
  val throw      : string -> 'a comp
  val choose     : 'a comp * 'a comp -> 'a comp
  val chooseList : 'a list -> 'a comp

  (* handlers: each eliminates one effect and forwards the rest
     (runNondet also eliminates throw) *)
  val runState  : int -> 'a comp -> ('a * int) comp
  val runReader : int -> 'a comp -> 'a comp
  val runWriter : 'a comp -> ('a * string list) comp
  val runExcept : 'a comp -> 'a outcome comp
  val runNondet : 'a comp -> 'a list comp
  val runNondetThrow : 'a comp -> 'a list comp   (* forwards throw *)
  val catch     : 'a comp -> (string -> 'a comp) -> 'a comp
  val run       : 'a comp -> 'a

  (* convenience: run a single-effect program to a concrete value *)
  val runStatePure  : int -> 'a comp -> 'a * int
  val evalState     : int -> 'a comp -> 'a
  val execState     : int -> 'a comp -> int
  val runReaderPure : int -> 'a comp -> 'a
  val runWriterPure : 'a comp -> 'a * string list
  val runExceptPure : 'a comp -> 'a outcome
  val runNondetPure : 'a comp -> 'a list
end
```

## Example

```sml
open Effects
infix 1 >>=

(* State: a counter *)
val counter = put 0 >>= (fn _ => modify (fn n => n + 1))
                    >>= (fn _ => modify (fn n => n * 10)) >>= (fn _ => get)
val (10, 10) = runStatePure 0 counter

(* Writer accumulates a log *)
val (7, ["hi","there"]) = runWriterPure (tell "hi" >>= (fn _ => tell "there"
                                                      >>= (fn _ => pure 7)))

(* Exception short-circuits and is caught *)
val Failure "boom" = runExceptPure (throw "boom" >>= (fn _ => pure 1))

(* Nondeterminism enumerates every path *)
val [11,21,12,22] = runNondetPure
  (chooseList [1,2] >>= (fn x => chooseList [10,20] >>= (fn y => pure (x + y))))
```

Running [`examples/demo.sml`](examples/demo.sml) with `make example` prints:

```
State (counter program):
  runStatePure 0  = (value, state) = (20, 20)

Reader (ask):
  runReaderPure 21 (ask+ask) = 42

Writer (tell):
  value = 7, log = [hello,world]

Exception (throw / catch):
  runExceptPure (throw) = Failure "kaboom"
  caught                = 6

Nondeterminism (choose):
  all results of [1,2] x [10,20] = [11,21,12,22]

Handler order (Exception vs State):
  Except inside State: Failure "boom", state survives = 5
```

## Build & test

Requires [MLton](http://mlton.org/) and/or [Poly/ML](https://polyml.org/).

```sh
make test        # build + run the suite under MLton
make test-poly   # run the suite under Poly/ML
make all-tests   # both
make example     # build + run the demo
make clean
```

## Installing with smlpkg

```sh
smlpkg add github.com/sjqtentacles/sml-effects
smlpkg sync
```

Reference `lib/github.com/sjqtentacles/sml-effects/effects.mlb` from your own
`.mlb` (MLton / MLKit), or feed `sources.mlb` to `tools/polybuild` (Poly/ML).

## Layout

```
sml.pkg                                       smlpkg manifest
Makefile                                      MLton + Poly/ML targets
.github/workflows/ci.yml                      CI: MLton + Poly/ML
lib/github.com/sjqtentacles/sml-effects/
  effects.sig    EFFECTS signature
  effects.sml    free-monad tree + handlers
  sources.mlb    ordered source list
  effects.mlb    public basis
examples/
  demo.sml       State/Reader/Writer/Exception/Nondet walkthrough
test/
  harness.sml    shared assertion harness
  test.sml       per-effect + combined + handler-order vectors (50 checks)
  entry.sml / main.sml
tools/polybuild  Poly/ML build wrapper
```

## Tests

50 deterministic checks: a State counter program (`eval`/`exec`/`runStatePure`
and `>>=` threading), Reader env injection, Writer log accumulation, Exception
`throw`/`catch` short-circuiting, and Nondeterminism enumeration (cartesian
products, branch pruning by `throw` and `chooseList []`); plus combined programs
(State+Writer, Reader+State, Exception+Nondeterminism) and the handler-order
semantics that decide whether state set before a `throw` survives. Run `make all-tests` to verify identical output
under both compilers.

## License

MIT. See [LICENSE](LICENSE).
