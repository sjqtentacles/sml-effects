(* effects.sig

   A small algebraic-effects system in pure Standard ML, emulated with a
   free-monad command tree and effect *handlers*.

   A computation `'a comp` is a tree of effect operations terminating in a
   `pure` value. Operations (`get`/`put`, `ask`, `tell`, `throw`, `choose`)
   build the tree; `bind` grafts continuations onto it. A *handler* walks the
   tree, interpreting the operation(s) it understands and *forwarding* the
   rest, eliminating one effect at a time. Stacking handlers and finishing with
   `run` extracts a value, and the handler *order* determines the semantics
   (e.g. whether state survives a thrown exception).

   To stay dual-compiler safe and monomorphic where it matters, the effects use
   fixed payloads: `int` mutable state, an `int` reader environment, and a
   `string` writer log. The result type `'a` stays polymorphic. No FFI,
   threads, clock or randomness: identical results under MLton and Poly/ML. *)

signature EFFECTS =
sig
  type 'a comp
  datatype 'a outcome = Success of 'a | Failure of string

  exception Unhandled

  (* ---- monadic core ---- *)
  val pure : 'a -> 'a comp
  val bind : 'a comp -> ('a -> 'b comp) -> 'b comp
  val >>=  : 'a comp * ('a -> 'b comp) -> 'b comp
  val map  : ('a -> 'b) -> 'a comp -> 'b comp
  val seq  : 'a comp list -> 'a list comp           (* sequence left-to-right *)

  (* ---- operations ---- *)
  val get        : int comp                         (* State *)
  val put        : int -> unit comp
  val modify     : (int -> int) -> unit comp
  val ask        : int comp                         (* Reader *)
  val tell       : string -> unit comp              (* Writer *)
  val throw      : string -> 'a comp                (* Exception *)
  val choose     : 'a comp * 'a comp -> 'a comp     (* Nondeterminism *)
  val chooseList : 'a list -> 'a comp              (* [] throws, and so prunes the branch *)

  (* ---- handlers (each eliminates one effect, forwards the others,
     except that runNondet also eliminates throw) ---- *)
  val runState  : int -> 'a comp -> ('a * int) comp
  val runReader : int -> 'a comp -> 'a comp
  val runWriter : 'a comp -> ('a * string list) comp
  val runExcept : 'a comp -> 'a outcome comp
  (* A branch that throws gives no result; its message is dropped. *)
  val runNondet : 'a comp -> 'a list comp
  (* The same, but throw is forwarded, so an outer runExcept reports it as a
     failure of the whole search. Only chooseList [] prunes a branch. *)
  val runNondetThrow : 'a comp -> 'a list comp
  val catch     : 'a comp -> (string -> 'a comp) -> 'a comp
  val run       : 'a comp -> 'a                     (* extract a fully-handled comp *)

  (* ---- convenience: run a single-effect program to a concrete value ---- *)
  val runStatePure  : int -> 'a comp -> 'a * int
  val evalState     : int -> 'a comp -> 'a
  val execState     : int -> 'a comp -> int
  val runReaderPure : int -> 'a comp -> 'a
  val runWriterPure : 'a comp -> 'a * string list
  val runExceptPure : 'a comp -> 'a outcome
  val runNondetPure : 'a comp -> 'a list
end
