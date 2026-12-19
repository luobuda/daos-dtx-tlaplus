------------------------------- MODULE Replay ------------------------------
EXTENDS Naturals
CONSTANT Bug
VARIABLE r
\* Reopen an active table with either a partial header (modern/legacy),
\* an aborted record, a corrupt slot, or a still-prepared entry.
Init == r \in [disk : {"legacy","partial","aborted","invalid","prepared"},
              pc : {"open"}, entry : {"none"}, record : {FALSE}, applied : {0},
              need : {FALSE}, failed : {FALSE}, exposed : {FALSE}]
Schedule ==
  /\ r.pc = "open" /\ Bug # "noIndex"
  /\ r' = [r EXCEPT !.pc = "index"]
Load ==
  /\ r.pc = "index"
  /\ r' = [r EXCEPT !.pc = "ready",
          !.entry = CASE r.disk \in {"partial","legacy"} -> "header"
                     [] r.disk = "prepared" /\ Bug = "notPrepared" -> "active"
                     [] r.disk = "prepared" \/ Bug = "resurrect" -> "P"
                     [] OTHER -> "none",
          !.record = r.disk = "prepared" \/ (r.disk = "legacy" /\ Bug = "trustOld")
                        \/ (r.disk = "partial" /\ Bug = "retainRecords"),
          !.need = r.disk = "prepared"]
Check ==
  /\ r.pc \in {"open","index"} /\ Bug = "earlyMissing"
  /\ r' = [r EXCEPT !.exposed = TRUE]
Fail ==
  /\ r.pc = "ready" /\ ~r.failed /\ r.entry = "P"
  /\ r' = [r EXCEPT !.failed = TRUE, !.need = (Bug # "clearEarly")]
Commit ==
  /\ r.pc = "ready"
  /\ r' = [r EXCEPT !.pc = "done", !.applied = IF r.record /\ (r.need \/ r.entry = "header")
                                             THEN 1 ELSE 0]
Next == Schedule \/ Load \/ Check \/ Fail \/ Commit
Spec == Init /\ [][Next]_r /\ WF_r(Next)
IndexSafe == r.disk \in {"aborted","invalid"} => r.entry = "none"
HeaderOnly == r.entry = "header" => ~r.record
Recovered == (r.pc \in {"ready","done"} /\ r.disk = "prepared") => r.entry = "P"
ExactlyOnce == r.pc = "done" => r.applied = IF r.disk = "prepared" THEN 1 ELSE 0
NoMissing == ~r.exposed
Progress == <>(r.pc = "done")
=============================================================================
