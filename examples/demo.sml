(* demo.sml - a tour of the effect handlers: State, Reader, Writer, Exception
   and Nondeterminism, plus handler-order semantics. Deterministic: identical
   output on every run and both compilers. *)

open Effects
infix 1 >>=

fun ints xs = "[" ^ String.concatWith "," (List.map Int.toString xs) ^ "]"
fun strs xs = "[" ^ String.concatWith "," xs ^ "]"
fun outc (Success n) = "Success " ^ Int.toString n
  | outc (Failure e) = "Failure \"" ^ e ^ "\""
fun outU (Success _) = "Success ()"
  | outU (Failure e) = "Failure \"" ^ e ^ "\""

(* State: a small counter program *)
val counter =
  put 0 >>= (fn _ => modify (fn n => n + 1)) >>= (fn _ =>
  modify (fn n => n + 1)) >>= (fn _ => modify (fn n => n * 10)) >>= (fn _ => get)
val () = print "State (counter program):\n"
val () = print ("  runStatePure 0  = (value, state) = ("
                ^ Int.toString (evalState 0 counter) ^ ", "
                ^ Int.toString (execState 0 counter) ^ ")\n")

(* Reader *)
val () = print "\nReader (ask):\n"
val rp = ask >>= (fn e => ask >>= (fn e2 => pure (e + e2)))
val () = print ("  runReaderPure 21 (ask+ask) = " ^ Int.toString (runReaderPure 21 rp) ^ "\n")

(* Writer *)
val () = print "\nWriter (tell):\n"
val wp = tell "hello" >>= (fn _ => tell "world" >>= (fn _ => pure 7))
val (wv, wlog) = runWriterPure wp
val () = print ("  value = " ^ Int.toString wv ^ ", log = " ^ strs wlog ^ "\n")

(* Exception + catch *)
val () = print "\nException (throw / catch):\n"
val ep = pure 1 >>= (fn _ => throw "kaboom") >>= (fn _ => pure 0)
val () = print ("  runExceptPure (throw) = " ^ outc (runExceptPure ep) ^ "\n")
val () = print ("  caught                = "
                ^ Int.toString (run (catch ep (fn e => pure (String.size e)))) ^ "\n")

(* Nondeterminism *)
val () = print "\nNondeterminism (choose):\n"
val np = chooseList [1,2] >>= (fn x => chooseList [10,20] >>= (fn y => pure (x + y)))
val () = print ("  all results of [1,2] x [10,20] = " ^ ints (runNondetPure np) ^ "\n")

(* Handler order matters *)
val () = print "\nHandler order (Exception vs State):\n"
val esp = put 5 >>= (fn _ => throw "boom") >>= (fn _ => put 99)
val (ocB, stB) = run (runState 0 (runExcept esp))
val () = print ("  Except inside State: " ^ outU ocB
                ^ ", state survives = " ^ Int.toString stB ^ "\n")
