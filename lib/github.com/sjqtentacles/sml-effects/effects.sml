(* effects.sml - algebraic effects via a free-monad command tree.

   `'a comp` is the free monad over the fixed operation set. `bind` grafts a
   continuation onto every leaf of the tree; each handler is a structural
   recursion that interprets its own operation(s) and rebuilds the node for
   every other operation (forwarding), so handlers compose by stacking. *)

structure Effects :> EFFECTS =
struct

  datatype 'a outcome = Success of 'a | Failure of string

  exception Unhandled

  (* The command tree. Constructors are private (the structure is sealed);
     `'a` is the eventual result type. State/Reader use `int`, Writer `string`. *)
  datatype 'a comp =
      Pure   of 'a
    | Get    of int -> 'a comp
    | Put    of int * (unit -> 'a comp)
    | Ask    of int -> 'a comp
    | Tell   of string * (unit -> 'a comp)
    | Throw  of string
    | Fail                       (* chooseList []: a throw that runNondetThrow prunes *)
    | Choose of 'a comp * 'a comp

  (* ---- monadic core ---- *)
  fun pure a = Pure a

  fun bind (Pure a) k = k a
    | bind (Get f) k = Get (fn s => bind (f s) k)
    | bind (Put (s, f)) k = Put (s, fn () => bind (f ()) k)
    | bind (Ask f) k = Ask (fn e => bind (f e) k)
    | bind (Tell (w, f)) k = Tell (w, fn () => bind (f ()) k)
    | bind (Throw e) _ = Throw e
    | bind Fail _ = Fail
    | bind (Choose (a, b)) k = Choose (bind a k, bind b k)

  infix 1 >>=
  fun c >>= k = bind c k

  fun map f c = bind c (fn x => Pure (f x))

  fun seq [] = Pure []
    | seq (c :: cs) = bind c (fn x => bind (seq cs) (fn xs => Pure (x :: xs)))

  (* What `catch` and `runExcept` report for `Fail`. *)
  val noChoices = "chooseList: no choices"

  (* ---- operations ---- *)
  val get = Get Pure
  fun put s = Put (s, Pure)
  fun modify f = Get (fn s => Put (f s, Pure))
  val ask = Ask Pure
  fun tell w = Tell (w, Pure)
  fun throw e = Throw e
  fun choose (a, b) = Choose (a, b)
  fun chooseList [] = Fail
    | chooseList [x] = Pure x
    | chooseList (x :: xs) = Choose (Pure x, chooseList xs)

  (* ---- handlers ---- *)
  fun runState s0 comp =
    let
      fun go s (Pure a) = Pure (a, s)
        | go s (Get f) = go s (f s)
        | go _ (Put (s', f)) = go s' (f ())
        | go s (Ask f) = Ask (fn e => go s (f e))
        | go s (Tell (w, f)) = Tell (w, fn () => go s (f ()))
        | go _ (Throw e) = Throw e
        | go _ Fail = Fail
        | go s (Choose (a, b)) = Choose (go s a, go s b)
    in go s0 comp end

  fun runReader e comp =
    let
      fun go (Pure a) = Pure a
        | go (Get f) = Get (fn s => go (f s))
        | go (Put (s, f)) = Put (s, fn () => go (f ()))
        | go (Ask f) = go (f e)
        | go (Tell (w, f)) = Tell (w, fn () => go (f ()))
        | go (Throw x) = Throw x
        | go Fail = Fail
        | go (Choose (a, b)) = Choose (go a, go b)
    in go comp end

  fun runWriter comp =
    let
      fun go acc (Pure a) = Pure (a, List.rev acc)
        | go acc (Get f) = Get (fn s => go acc (f s))
        | go acc (Put (s, f)) = Put (s, fn () => go acc (f ()))
        | go acc (Ask f) = Ask (fn e => go acc (f e))
        | go acc (Tell (w, f)) = go (w :: acc) (f ())
        | go _ (Throw x) = Throw x
        | go _ Fail = Fail
        | go acc (Choose (a, b)) = Choose (go acc a, go acc b)
    in go [] comp end

  fun runExcept comp =
    let
      fun go (Pure a) = Pure (Success a)
        | go (Throw e) = Pure (Failure e)
        | go Fail = Pure (Failure noChoices)
        | go (Get f) = Get (fn s => go (f s))
        | go (Put (s, f)) = Put (s, fn () => go (f ()))
        | go (Ask f) = Ask (fn e => go (f e))
        | go (Tell (w, f)) = Tell (w, fn () => go (f ()))
        | go (Choose (a, b)) = Choose (go a, go b)
    in go comp end

  (* `onThrow e` is what a branch ending in `throw e` becomes. *)
  fun nondetWith onThrow comp =
    let
      fun go (Pure a) = Pure [a]
        | go Fail = Pure []
        | go (Throw e) = onThrow e
        | go (Choose (a, b)) =
            bind (go a) (fn xs => bind (go b) (fn ys => Pure (xs @ ys)))
        | go (Get f) = Get (fn s => go (f s))
        | go (Put (s, f)) = Put (s, fn () => go (f ()))
        | go (Ask f) = Ask (fn e => go (f e))
        | go (Tell (w, f)) = Tell (w, fn () => go (f ()))
    in go comp end

  fun runNondet comp = nondetWith (fn _ => Pure []) comp
  fun runNondetThrow comp = nondetWith Throw comp

  fun catch comp handler =
    let
      fun go (Pure a) = Pure a
        | go (Throw e) = handler e
        | go Fail = handler noChoices
        | go (Get f) = Get (fn s => go (f s))
        | go (Put (s, f)) = Put (s, fn () => go (f ()))
        | go (Ask f) = Ask (fn e => go (f e))
        | go (Tell (w, f)) = Tell (w, fn () => go (f ()))
        | go (Choose (a, b)) = Choose (go a, go b)
    in go comp end

  fun run (Pure a) = a
    | run _ = raise Unhandled

  (* ---- convenience runners ---- *)
  fun runStatePure s comp = run (runState s comp)
  fun evalState s comp = #1 (runStatePure s comp)
  fun execState s comp = #2 (runStatePure s comp)
  fun runReaderPure e comp = run (runReader e comp)
  fun runWriterPure comp = run (runWriter comp)
  fun runExceptPure comp = run (runExcept comp)
  fun runNondetPure comp = run (runNondet comp)
end
