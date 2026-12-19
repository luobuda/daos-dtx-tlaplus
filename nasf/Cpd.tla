------------------------------- MODULE Cpd ---------------------------------
EXTENDS Naturals, FiniteSets
CONSTANT Bug
VARIABLE x
\* Two distinct XIDs at the same epoch. Each reads a key then writes it.
Init == x = [reads |-> {}, accepted |-> {}, phase |-> "new", dirty |-> FALSE,
             changed |-> FALSE, handle |-> TRUE, durable |-> FALSE, remote |-> FALSE]
Read(i) ==
  /\ i \notin x.reads /\ (x.reads = {} \/ Bug = "sameEpoch")
  /\ x' = [x EXCEPT !.reads = @ \cup {i}]
Prepare(i) ==
  /\ i \in x.reads \ x.accepted
  /\ x' = [x EXCEPT !.accepted = @ \cup {i}]
\* Separate CPD lifecycle. Leader has no local write, follower modifies data.
Pack ==
  /\ x.phase = "new"
  /\ x' = [x EXCEPT !.phase = "wait", !.dirty = (Bug # "readOnly")]
Change ==
  /\ x.phase = "wait" /\ ~x.changed
  /\ x' = [x EXCEPT !.changed = TRUE]
Cancel ==
  /\ x.phase = "wait" /\ x.handle
  /\ x' = [x EXCEPT !.handle = FALSE]
Resume ==
  /\ x.phase = "wait"
  /\ x' = [x EXCEPT !.phase =
        IF (~x.handle /\ Bug # "reuse") \/ (x.changed /\ Bug # "sameMap")
        THEN "retry" ELSE "prepare"]
Store ==
  /\ x.phase = "prepare"
  /\ x' = [x EXCEPT !.phase = "complete", !.durable = (Bug # "noOp"), !.remote = TRUE]
Next == (\E i \in 1..2 : Read(i) \/ Prepare(i)) \/ Pack \/ Change \/ Cancel \/ Resume \/ Store
SingleSponsor == Cardinality(x.accepted) <= 1
Modified == x.phase # "new" => x.dirty
Valid == x.phase \in {"prepare","complete"} => x.handle /\ ~x.changed
Evidence == x.remote => x.durable
=============================================================================
