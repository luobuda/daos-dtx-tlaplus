"""Build the historical PR tables offline from the audit and recorded TLC runs."""
import csv
import re
from collections import defaultdict, Counter
from pathlib import Path

root = Path(__file__).resolve().parents[1]
audit = root / "audit"
report = (audit / "logs/nasf.txt").read_text()


def load(name):
    with (audit / name).open(newline="") as f:
        return list(csv.DictReader(f))


def link(label, path):
    if not path.startswith("https://"):
        assert (audit / path).is_file(), path
    return f"[{label}]({path})"


def violation(path):
    text = (audit / path).read_text()
    match = re.search(r"Error: (?:Invariant|Temporal property) (\w+) (?:is|was) violated", text)
    assert match, path
    return match[1]


def passed(text):
    match = re.search(r"([\d,]+) distinct states found, 0 states left on queue", text)
    assert match, text[-300:]
    return int(match[1].replace(",", ""))


def baseline(path):
    text = (audit / path).read_text()
    assert "Model checking completed. No error" in text, path
    return passed(text)


pairs = {
    "19779": ("CollectiveCheck.tla", "logs/rank-local.log", "logs/rank-19779.log"),
    "19832": ("RestartPacking.tla", "logs/slot-local.log", "logs/slot-19832.log"),
    "19819": ("../MVCC.tla", "../mvcc/logs/master-all.log", "../mvcc/logs/pr-all.log"),
    "19822": ("BioReuse.tla", "logs/old-bio.log", "logs/bio-19822.log"),
}
witness = {"NoDeferred", "NoPinRetry", "NoCorrupt"}
core = {"Local", "Cluster"}


def evidence(row):
    if row["PR"] in pairs:
        yield (*pairs[row["PR"]], "Policy comparison")
        return
    for case in row["Case"].split(" / "):
        found = []
        for module in row["Model"].split(" + "):
            if module in core:
                trace = f"../results/{case}.log"
                if (audit / trace).exists() and f"/{module}.tla" in (audit / trace).read_text():
                    found.append((f"../{module}.tla", trace, f"../results/{module}.log"))
            else:
                trace = f"../nasf/traces/{module}-{case}.txt"
                if (audit / trace).exists():
                    assert f"{module}-{case} OK " in report
                    found.append((f"../nasf/{module}.tla", trace, "logs/nasf.txt"))
        assert len(found) == 1, (case, found)
        kind = "Witness" if case in witness else "Related model"
        if case in {"staleMap", "readmit", "unchangedMbs"}:
            kind = "Conditional"
        yield (*found[0], kind)


mapped = load("model-map.csv")
notes = {r["PR"]: r for r in load("findings.csv") if r["PR"].isdigit()}
assert set(notes) - {r["PR"] for r in mapped} == {"19819", "19822"}
for pr in ["19819", "19822"]:
    n = notes[pr]
    mapped.append({"PR": pr, "Status": n["Status at 2026-12-18"], "URL": n["Source"],
                   "Title": n["Path"], "Modeled behavior": n["Change or follow-up"]})

sections = defaultdict(dict)
records = []
for r in mapped:
    pr = r["PR"]
    key = {"19819": "MVCC · other author", "19822": "BIO · other author"}.get(pr, r["Title"].split()[0])
    behavior = r["Modeled behavior"]
    if pr in pairs:
        behavior = notes[pr]["Trigger"] + " " + notes[pr]["Change or follow-up"]
    if r.get("Case") == "unchangedMbs":
        behavior = "Fence delayed ABORTs during resend. The identical-membership trace assumes a relaxed guard. Regular CPD leader changes alter slot zero."
    if r.get("Case", "").startswith("pre19828"):
        behavior = "Reject an excluded former leader after restart. Only pre19828 models the old sender policy. The other two cases add environmental assumptions."
    section = r["Status"]
    if pr in pairs:
        section = "Policy comparisons"
    header = (key, behavior, r.get("Case"), r["Status"])
    group = sections[section].setdefault(header, [[], [], [], []])
    group[0].append(link("#" + pr, r["URL"]))
    for model, trace, control, kind in evidence(r):
        module = Path(model).stem
        prop = violation(trace)
        case = Path(trace).stem.removeprefix(module + "-")
        if control == "logs/nasf.txt":
            line = next(x for x in report.splitlines() if x.startswith(module + "-none OK 0 "))
            count = passed(line)
            assert any(x.startswith(f"{module}-{case} OK ") and f" {prop} " in x for x in report.splitlines())
        else:
            count = baseline(control)
        records.append([pr, r["Status"], key, r["Title"], behavior, kind, module, case, prop,
                        "PASS", count, r["URL"], model, trace, control])
        for col, value in enumerate([link(module, model),
                link(f"{case} → {prop}", trace) + (" (" + kind.lower() + ")" if kind in {"Conditional", "Witness"} else ""),
                link(f"{module} PASS · {count:,}", control)], 1):
            if value not in group[col]:
                group[col].append(value)

counts = Counter(r["Status"] for r in mapped[:-2])
lines = ["# Historical DAOS fixes and TLA+ checks", "",
         "This table connects historical changes to saved model runs. See the [current review](../README.md) for my preliminary assessment of a00e3a68c.", "",
         f"The [Nasf-Fan mapping](model-map.csv) contains {sum(counts.values())} PRs in the December 18, 2026 audit snapshot. It records {counts['Merged']} merged, {counts['Open']} open and {counts['Closed without merge']} closed without merge. Two additional PRs by other authors cover MVCC and BIO. Status is frozen at the audit date. Rows group PRs sharing an issue, behavior, case and status, including backports.", "",
         "[Filterable CSV](bugfixes.csv) · [Merged changes](#merged) · [Open](#open) · [Closed without merge](#closed-without-merge) · [Diagrams](../archive/diagrams.md)", "",
         "## How to read the evidence", "",
         "- **Policy comparisons** link two configurations representing earlier and revised behavior. The comparison covers the modeled change only.",
         "- **Related models** test a protocol rule with selected guards weakened. The control uses the module's normal configuration. Several PRs can share that run. A PASS does not certify the C patch or each backport.",
         "- **Witness** means TLC reached a selected state. **Conditional** means the schedule depends on extra assumptions. Neither demonstrates a production failure.",
         "- Each trace links to the violated predicate. The number after PASS counts distinct states in the control. For the shared [regression report](logs/nasf.txt), look up the module name followed by `-none`. Counts across rows overlap.", ""]
for section in ["Policy comparisons", "Merged", "Open", "Closed without merge"]:
    lines += ["## " + section, ""]
    if section == "Policy comparisons":
        lines += ["These four comparisons include two proposals marked open in the snapshot. The reviewed revision a00e3a68c includes #19779 and #19822. The other sections list related model coverage only.", ""]
    lines += ["| Issue and PR | Behavior or correction | TLA+ | Trace → predicate | Control · states |",
              "|---|---|---|---|---|"]
    for (key, behavior, _, status), (prs, models, traces, controls) in sections[section].items():
        first = key + "<br>" + " ".join(prs)
        if section == "Policy comparisons":
            first += "<br>" + status
        lines.append("| " + " | ".join([first, behavior.replace("|", "\\|"), "<br>".join(models),
                                          "<br>".join(traces), "<br>".join(controls)]) + " |")
    lines.append("")
(audit / "bugfixes.md").write_text("\n".join(lines))
with (audit / "bugfixes.csv").open("w", newline="") as f:
    writer = csv.writer(f, lineterminator="\n")
    writer.writerow(["PR", "Snapshot status", "Issue or attribution", "Title or topic", "Behavior",
                     "Evidence", "Module", "Case", "Trace predicate", "Control result", "Distinct states",
                     "PR URL", "Model path", "Trace path", "Control report"])
    writer.writerows(records)
print(len(mapped), "PRs,", len(records), "PR/case pairs,", len({r[13] for r in records}), "traces")
