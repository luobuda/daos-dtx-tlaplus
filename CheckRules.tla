---------------------------- MODULE CheckRules ----------------------------
EXTENDS Integers
\* Positive values from enum dtx_status. Negative values are error classes.
Prepared == 1
Evidence == {2,4}
Corrupted == 3
Excluded == -1
Missing == -2
IoErr == -3
Busy == -4
Timeout == -5
ReduceCheck(a,b) ==
 CASE a \in Evidence -> a
   [] b \in Evidence -> b
   [] b \in {Prepared,Excluded} -> IF a \in {0,Corrupted} THEN b ELSE a
   [] b = Corrupted -> IF a = 0 THEN b ELSE a
   [] b >= 0 -> IF a = Missing THEN a ELSE IoErr
   [] OTHER -> IF b = Missing \/ a >= 0 \/ a \notin {IoErr,Missing} THEN b ELSE a
Decision(r,enough) ==
 CASE r \in Evidence -> "yes"
   [] r = Prepared -> IF enough THEN "yes" ELSE "corrupt"
   [] r = Missing -> "no"
   [] r \in {Busy,Timeout} -> "retry"
   [] OTHER -> "skip"

\* #19779 changes the shared reducer; the old rule remains available
\* for the checked-out revision a6900356a.
OldEpoch == -6
Upstream(a,b) ==
 CASE b \in Evidence -> b
   [] a \in Evidence -> a
   [] Busy \in {a,b} -> Busy
   [] OldEpoch \in {a,b} -> OldEpoch
   [] b = Excluded -> ReduceCheck(a,Prepared)
   [] OTHER -> ReduceCheck(a,b)
=============================================================================
