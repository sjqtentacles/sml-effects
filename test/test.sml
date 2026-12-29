(* Tests for sml-effects: State (get/put/modify), Reader (ask), Writer (tell),
   Exception (throw/catch), and Nondeterminism (choose), plus handler-order
   semantics when effects are combined. Reference values computed by hand. *)

structure Tests =
struct
  open Harness
  open Effects
  infix 1 >>=

  fun failMsg (Failure e) = e
    | failMsg (Success _) = "<success>"

  fun runAll () =
    let
      (* ------------------- State ------------------- *)
      val () = section "State: get / put / modify"
      val countProg =
        bind (put 0) (fn _ =>
        bind (modify (fn n => n + 1)) (fn _ =>
        bind (modify (fn n => n + 1)) (fn _ =>
        bind (modify (fn n => n * 10)) (fn _ =>
        get))))
      val () = checkInt "eval counter" (20, evalState 100 countProg)
      val () = checkInt "exec counter (final state)" (20, execState 100 countProg)
      val () = check "runStatePure pair" ((20, 20) = runStatePure 0 countProg)
      val () = checkInt "put then get" (42, evalState 0 (bind (put 42) (fn _ => get)))
      val () = checkInt "initial state via get" (7, evalState 7 get)
      val () = checkInt "modify only" (8, execState 7 (modify (fn n => n + 1)))
      (* state threads through >>= *)
      val incBy = fn d => modify (fn n => n + d)
      val sumProg = incBy 1 >>= (fn _ => incBy 2) >>= (fn _ => incBy 3) >>= (fn _ => get)
      val () = checkInt ">>= threads state" (6, evalState 0 sumProg)

      (* ------------------- Reader ------------------- *)
      val () = section "Reader: ask"
      val readerProg = bind ask (fn e => bind ask (fn e2 => pure (e + e2)))
      val () = checkInt "ask injects env (7+7)" (14, runReaderPure 7 readerProg)
      val () = checkInt "ask injects env (3+3)" (6, runReaderPure 3 readerProg)
      val () = checkInt "single ask" (99, runReaderPure 99 ask)
      val () = checkInt "map over ask" (10, runReaderPure 5 (map (fn x => x * 2) ask))

      (* ------------------- Writer ------------------- *)
      val () = section "Writer: tell"
      val writerProg =
        bind (tell "a") (fn _ =>
        bind (tell "b") (fn _ =>
        bind (tell "c") (fn _ => pure 42)))
      val (wv, wlog) = runWriterPure writerProg
      val () = checkInt "writer value" (42, wv)
      val () = checkStringList "writer log in order" (["a","b","c"], wlog)
      val (_, emptyLog) = runWriterPure (pure 1)
      val () = checkStringList "no tells -> empty log" ([], emptyLog)
      val (sv, slog) = runWriterPure (seq [tell "x", tell "y", tell "z"])
      val () = checkInt "seq length" (3, List.length sv)
      val () = checkStringList "seq log" (["x","y","z"], slog)

      (* ------------------- Exception ------------------- *)
      val () = section "Exception: throw / catch"
      val okProg = bind (pure 1) (fn x => pure (x + 1))
      val throwProg = bind (pure 1) (fn _ => bind (throw "boom") (fn _ => pure 999))
      val () = check "no throw -> Success 2" (runExceptPure okProg = Success 2)
      val () = check "throw -> Failure" (runExceptPure throwProg = Failure "boom")
      val () = check "throw short-circuits (999 never used)"
                 (runExceptPure throwProg = Failure "boom")
      (* catch recovers *)
      val caught = catch throwProg (fn e => pure (String.size e))
      val () = checkInt "catch recovers (size \"boom\"=4)" (4, run caught)
      val () = check "catch then runExcept -> Success" (runExceptPure caught = Success 4)
      val notCaught = catch okProg (fn _ => pure 0)
      val () = checkInt "catch passes through success" (2, run notCaught)
      val () = checkString "failMsg of Failure" ("boom", failMsg (runExceptPure throwProg))

      (* ------------------- Nondeterminism ------------------- *)
      val () = section "Nondeterminism: choose"
      val nd = choose (pure 1, choose (pure 2, pure 3))
      val () = checkIntList "choose enumerates" ([1,2,3], runNondetPure nd)
      val ndPairs =
        bind (chooseList [1,2]) (fn x =>
        bind (chooseList [10,20]) (fn y => pure (x + y)))
      val () = checkIntList "cartesian product" ([11,21,12,22], runNondetPure ndPairs)
      val () = checkIntList "chooseList single" ([5], runNondetPure (chooseList [5]))
      val () = checkIntList "chooseList empty -> []" ([], runNondetPure (chooseList ([] : int list)))
      (* throw prunes a branch *)
      val ndPrune = choose (pure 1, choose (throw "x", pure 3))
      val () = checkIntList "throw prunes branch" ([1,3], runNondetPure ndPrune)
      val () = checkIntList "all throw -> []"
                 ([], runNondetPure (choose (throw "a", throw "b") : int comp))
      (* so does an empty choice *)
      val none : int comp = chooseList []
      val ndNone = choose (pure 1, choose (none, pure 3))
      val () = checkIntList "empty choice prunes branch" ([1,3], runNondetPure ndNone)
      val () = checkIntList "bind after empty choice"
                 ([2,4], runNondetPure (bind ndNone (fn x => pure (x + 1))))
      val () = checkInt "catch sees an empty choice" (22, run (catch none (pure o String.size)))
      val () = check "runExcept reports an empty choice"
                 (runExceptPure none = Failure "chooseList: no choices")
      val () = checkRaises "run (chooseList []) raises Unhandled" (fn () => run none)

      (* ------------------- combined: Exception + Nondeterminism ------------------- *)
      val () = section "combined: Exception + Nondeterminism"
      val diskFull = choose (pure 1, throw "disk full")
      val () = check "runNondet drops a throw"
                 (run (runExcept (runNondet diskFull)) = Success [1])
      val () = check "runNondetThrow forwards a throw to runExcept"
                 (run (runExcept (runNondetThrow diskFull)) = Failure "disk full")
      val () = check "runNondetThrow prunes an empty choice"
                 (run (runExcept (runNondetThrow ndNone)) = Success [1,3])
      val () = check "except inside: one outcome per branch"
                 (run (runNondet (runExcept diskFull)) = [Success 1, Failure "disk full"])
      val () = checkRaises "run after runNondetThrow with an unhandled throw raises"
                 (fn () => run (runNondetThrow diskFull))
      val () = check "empty choice is forwarded by the other handlers"
                 (List.null (run (runNondetThrow (runState 0 (runReader 0 (runWriter none))))))

      (* ------------------- combined: State + Writer ------------------- *)
      val () = section "combined: State + Writer"
      val swProg =
        bind (put 5) (fn _ =>
        bind (tell "set5") (fn _ =>
        bind (modify (fn n => n + 1)) (fn _ =>
        bind (tell "inc") (fn _ => get))))
      val ((v, st), log) = run (runWriter (runState 0 swProg))
      val () = checkInt "combined value (get=6)" (6, v)
      val () = checkInt "combined final state" (6, st)
      val () = checkStringList "combined log" (["set5","inc"], log)

      (* ------------------- combined: Reader + State ------------------- *)
      val () = section "combined: Reader + State"
      (* add the environment into the state, twice *)
      val rsProg =
        bind ask (fn e =>
        bind (modify (fn n => n + e)) (fn _ =>
        bind (modify (fn n => n + e)) (fn _ => get)))
      val rsVal = run (runReader 10 (runState 0 rsProg))
      val () = check "reader feeds state (0+10+10=20)" ((20, 20) = rsVal)

      (* ------------------- handler order: Exception vs State ------------------- *)
      val () = section "handler order: Exception vs State"
      val esProg = bind (put 5) (fn _ => bind (throw "boom") (fn _ => put 99))
      (* State inside, Except outside: the thrown exception discards state *)
      val ocA = run (runExcept (runState 0 esProg))
      val () = checkString "state-inside: still Failure" ("boom", failMsg ocA)
      (* Except inside, State outside: state set before the throw survives *)
      val (ocB, stB) = run (runState 0 (runExcept esProg))
      val () = checkString "except-inside: Failure" ("boom", failMsg ocB)
      val () = checkInt "except-inside: state survives as 5" (5, stB)

      (* ------------------- run / Unhandled ------------------- *)
      val () = section "run on fully-handled vs unhandled"
      val () = checkInt "run (pure 7)" (7, run (pure 7))
      val () = checkRaises "run get raises Unhandled" (fn () => run get)
      val () = checkRaises "run (tell) raises Unhandled" (fn () => run (tell "x"))
    in
      Harness.run ()
    end

  val run = runAll
end
