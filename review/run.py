"""Run from any directory. A witness is an expected violation of a named predicate."""
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parents[1]
logs = Path(tempfile.mkdtemp(prefix="daos-review-"))
print(f"TLC logs and configurations: {logs}", flush=True)
rows = []
env = os.environ.copy()
jdk = Path("/opt/homebrew/opt/openjdk@17/bin")
if jdk.is_dir() and not env.get("JAVA_HOME"):
    env["PATH"] = str(jdk) + os.pathsep + env["PATH"]


def run(module, name, mode, inv="", prop="", fail="", spec="Spec"):
    if len(sys.argv) > 1 and module not in sys.argv[1:]:
        return
    config = f'SPECIFICATION {spec}\nCONSTANT Route = "{mode}"\nCHECK_DEADLOCK FALSE\n'
    if inv:
        config += "INVARIANT " + inv + "\n"
    if prop:
        config += "PROPERTY " + prop + "\n"
    cfg = logs / (name + ".cfg")
    cfg.write_text(config)
    result = subprocess.run(["./test.sh", "-config", str(cfg), "review/" + module],
                            cwd=root, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                            text=True, timeout=120)
    output = "\n".join(line for line in result.stdout.splitlines()
                       if not line.startswith(("Parsing file ", "Running breadth-first"))) + "\n"
    (logs / (name + ".log")).write_text(output.replace(str(root), "<repo>"))
    if fail:
        temporal = fail in prop.split()
        expected = ("Temporal property " if temporal else "Invariant ") + fail
        ok = result.returncode == (13 if temporal else 12) and (
            "Error: " + expected + " was violated" in output or
            "Error: " + expected + " is violated" in output)
    else:
        ok = result.returncode == 0 and "Model checking completed. No error has been found" in output
    counts = re.findall(r"([\d,]+) distinct states found", output)
    if not ok or not counts:
        sys.exit(f"{name} unexpected result {result.returncode}\n{output[-1600:]}")
    row = [module, name, mode, spec, inv + (" " + prop if prop else ""), fail or "-", counts[-1]]
    print(name, fail or "pass", counts[-1], flush=True)
    rows.append(row)


for route in ("async", "sync", "restart", "syncBoot"):
    run("Handoff", "handoff-" + route, route, "QueueSafe AsyncHandoff", "AfterScan QueuedProgress")
    run("Handoff", "event-" + route, route, prop="Progress", spec="WithEvent",
        fail="Progress" if route == "sync" else "")
run("Handoff", "stable", "async", prop="Progress", fail="Progress")
for mode, tag, check in [("async", "old", "NewRead"), ("async", "orphan", "NoOrphan"),
                         ("sync", "fallback", "NoFallbackGap"), ("sync", "skip", "NoSkip")]:
    run("Handoff", tag, mode, check, fail=check)
run("Handoff", "sync-visible", "sync", "NewRead")

run("Handoff", "same-version", "same", prop="Progress", spec="WithEvent", fail="Progress")
for mode in ("full", "prefix", "unequal", "cold", "distinct", "resident", "replay"):
    run("CpdCycle", "cycle-" + mode, mode, "Published Serializable",
        fail="Serializable" if mode in ("full", "prefix") else "")
run("CpdCycle", "publication", "full", "Published OrderCheck")
run("CpdCycle", "lost-owner", "full", "NoLostOwner", fail="NoLostOwner")
run("CpdCycle", "one-commit", "unequal", "NoSingleCommit", fail="NoSingleCommit")
for mode in ("fresh", "oldPublication", "rejoin", "barrier", "late", "lost", "recheck", "noBoot"):
    run("Authority", "map-" + mode, mode, "Agreement",
        fail="Agreement" if mode in ("oldPublication", "rejoin") else "")
for mode, check in [("fresh","NoExcluded"), ("noBoot","NoFence"), ("late","NoTimeout"),
                    ("barrier","NoRecovery"), ("fresh","NoAbort")]:
    run("Authority", "map-" + check, mode, check, fail=check)
for mode in ("stable","unrelated","excluded"):
    run("Resend", "mbs-" + mode, mode, "MapGuard EpochGuard SwitchGuard NoOldAuthority")
for mode, check in [("unrelated","NoSkip"), ("excluded","NoMismatch"),
                    ("excluded","NoSwitch"), ("unrelated","NeverPass")]:
    run("Resend", "mbs-" + check, mode, check, fail=check)
for mode in ("resync", "refresh", "timeout", "excluded"):
    run("Pin", "pin-" + mode, mode, "Safe Reserved")
for mode, check in [("resync","NoReject"), ("refresh","NoReject"), ("excluded","NoReject"),
                    ("resync","NoAbort"), ("refresh","NoAbort"), ("resync","NoSuccess"),
                    ("timeout","NoOverlap"), ("timeout","NoRetry"), ("dual","NoBadAck")]:
    run("Pin", "pin-" + mode + "-" + check, mode, check, fail=check)
for mode in ("peerResident", "peerReverse", "peerHot"):
    run("CpdCycle", mode, mode, "Published VoteSafety Serializable",
        fail="Serializable" if mode == "peerHot" else "")
run("CpdCycle", "peer-veto", "peerResident", "NoPeerVeto", fail="NoPeerVeto")
run("CpdCycle", "peer-votes", "peerHot", "Published VoteSafety")
if len(sys.argv) == 1:
    clean = sum(row[5] == "-" for row in rows)
    summary = (
        f"All {len(rows)} runs matched their expected outcomes. "
        f"{clean} completed without a violation. The remaining {len(rows) - clean} "
        "produced the requested trace.\n\n"
        "A dash means the bounded check passed. A named predicate identifies an "
        "expected violation in that configuration. Some predicates deliberately "
        "deny a reachable event. For example, violating NoSuccess shows that a leader "
        "can succeed. Other traces depend on explicit environmental assumptions. "
        "See the [model guide](README.md) for the assumptions behind each run.\n\n"
    )
    lines = ["| Module | Case | Route | Spec | Checks | Expected violation | Distinct states |",
             "|---|---|---|---|---|---|---:|"]
    for row in rows:
        example = root / "review/examples" / (row[1] + ".log")
        if example.is_file():
            row[1] = f"[{row[1]}](examples/{example.name})"
        lines.append("| " + " | ".join(row) + " |")
    (root / "review/results.md").write_text("# TLC runs\n\n" + summary + "\n".join(lines) + "\n")
