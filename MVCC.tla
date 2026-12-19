------------------------------ MODULE MVCC ------------------------------
EXTENDS Naturals, Sequences, ILogTable
CONSTANTS Version, Focus
VARIABLE x
\* One dkey and its akey. Version 1 contains foo. Version 2 is a CPD.
\* D/A store punch and update minor epochs. refD/refA use API semantics only.
Zero == [p |-> 0, u |-> 0]
Init == x = [phase |-> "run", hist |-> <<>>, d |-> Zero, a |-> Zero,
             refD |-> TRUE, refA |-> TRUE, refVal |-> "foo", val |-> <<0,"foo">>,
             published |-> "foo", read |-> "-", rc |-> "-", want |-> "-"]
Exists(e,parent) ==
  (IF Version = "master" THEN Master ELSE Patched)[1+16*parent+4*e.p+e.u] = 1
D == Exists(x.d,0)
A == Exists(x.a,x.d.p)
\* The value tree uses the latest write, unlike an incarnation log.
Result(op,d,a) ==
 CASE op = "update" /\ ~(d /\ a) -> "NONEXIST"
   [] op = "insertA" /\ a -> "EXIST"
   [] op = "insertD" /\ d -> "EXIST"
   [] op = "condA" /\ ~a -> "NONEXIST"
   [] op = "condD" /\ ~d -> "NONEXIST"
   [] OTHER -> "OK"
Ops == {"punchD","punchA","put","update","insertA","insertD","condA","condD"}
Allowed(i) ==
 IF Focus = "all" THEN Ops
 ELSE IF i = 1 THEN {Focus} ELSE IF i = 2 THEN {"put"} ELSE {"update"}
Issue ==
 /\ x.phase = "run" /\ Len(x.hist) < 3
 /\ LET i == Len(x.hist)+1
    IN \E op \in Allowed(i) :
      LET rc == Result(op,D,A)
          pd == op \in {"punchD","condD"}
          pa == op \in {"punchA","condA"}
          wr == ~(pd \/ pa)
          v == <<"first","bar","baz">>[i]
      IN x' = [x EXCEPT !.hist = Append(@,op), !.rc = rc,
              !.want = Result(op,x.refD,x.refA),
              !.phase = IF rc = "OK" THEN "run" ELSE "failed",
              !.d.p = IF pd /\ rc = "OK" THEN i ELSE @,
              !.a.p = IF pa /\ rc = "OK" THEN i ELSE @,
              !.d.u = IF wr /\ ~D /\ rc = "OK" THEN i ELSE @,
              !.a.u = IF wr /\ ~A /\ rc = "OK" THEN i ELSE @,
              !.refD = IF rc # "OK" THEN @ ELSE wr \/ (~pd /\ @),
              !.refA = IF rc # "OK" THEN @ ELSE wr,
              !.refVal = IF rc # "OK" THEN @ ELSE IF wr THEN v ELSE "none",
              !.val = IF rc = "OK" /\ wr THEN <<i,v>> ELSE @]
\* Fetch data by last value version, masked by both levels of punch.
Fetch == LET t == x.val[1]
         IN IF (x.d.p > 0 /\ x.d.p >= t) \/ (x.a.p > 0 /\ x.a.p >= t)
            THEN "none" ELSE IF t = 0 THEN "foo" ELSE x.val[2]
Prepare == /\ x.phase = "run" /\ Len(x.hist) = 3
           /\ x' = [x EXCEPT !.phase = "P"]
Abort == /\ x.phase \in {"run","failed","P","reindex"}
         /\ x' = [x EXCEPT !.phase = "aborted"]
Mark == /\ x.phase \in {"P","reindex"}
        /\ x' = [x EXCEPT !.phase = "M", !.published = Fetch]
Crash == /\ x.phase \in {"P","M"}
         /\ x' = [x EXCEPT !.phase = IF @ = "M" THEN "resync" ELSE "reindex"]
Recover == /\ x.phase = "resync" /\ x' = [x EXCEPT !.phase = "M"]
Commit == /\ x.phase = "M" /\ x' = [x EXCEPT !.phase = "C"]
Read == /\ x.phase \in {"P","M","C","aborted","reindex","resync"}
        /\ x' = [x EXCEPT !.read = CASE x.phase \in {"P","reindex","resync"} -> "retry"
                                     [] x.phase = "aborted" -> "foo"
                                     [] OTHER -> x.published]
Next == Issue \/ Prepare \/ Abort \/ Mark \/ Crash \/ Recover \/ Commit \/ Read
Conditional == x.rc = x.want
KeyState == x.phase = "C" => (D = x.refD /\ A = x.refA)
OwnValue == x.phase = "run" => Fetch = x.refVal
Atomic == /\ (x.phase \in {"aborted","run","failed","P","reindex"} => x.published = "foo")
          /\ (x.phase \in {"M","C","resync"} => x.published = x.refVal)
          /\ (x.read \notin {"-","retry"} => x.read = x.published)
NoBaz == ~(x.phase = "C" /\ x.read = "baz" /\ D /\ A)
CheckinsertA == (Len(x.hist) = 3 /\ x.hist[3] = "insertA") => Conditional
CheckinsertD == (Len(x.hist) = 3 /\ x.hist[3] = "insertD") => Conditional
CheckcondA == (Len(x.hist) = 3 /\ x.hist[3] = "condA") => Conditional
CheckcondD == (Len(x.hist) = 3 /\ x.hist[3] = "condD") => Conditional
====
