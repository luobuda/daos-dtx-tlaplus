"""Remove local paths, machine details and wall-clock timestamps from saved TLC output."""
from pathlib import Path
import os
import re
import tempfile

base = Path(__file__).resolve().parent
daos = Path(os.environ.get("DAOS_ROOT", base.parent / "daos")).expanduser().resolve()
jar = Path(os.environ.get("TLA2TOOLS_JAR", daos / "tla2tools.jar")).expanduser().resolve()
paths = [(jar, "<TLA2TOOLS_JAR>"), (base, "<REPO>"), (daos, "<DAOS_ROOT>"),
         (Path.home(), "<HOME>"), (Path(tempfile.gettempdir()), "<TMP>")]

for folder in ("results", "audit/logs", "serial/logs", "mvcc/logs", "nasf/traces", "review/examples"):
    for log in (base / folder).iterdir():
        if log.suffix not in {".log", ".txt"}:
            continue
        original = log.read_text()
        text = re.sub(r"(?m)^Running .*Model-Checking .*\[pid:.*\n?", "", original)
        text = re.sub(r" (?:at )?\(?\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}\)?", "", text)
        for path, replacement in paths:
            text = re.sub(re.escape(str(path)) + r"(?=[/!\s)]|$)", replacement, text)
        text = re.sub(r"(?:/private)?/var/folders/[^/]+/[^/]+/T/", "<TMP>/", text)
        text = re.sub(r"(?:/Users|/home)/[^/\s]+/", "<HOME>/", text)
        text = re.sub(r"<TMP>/[^/\s)]+", "<TMP>/run", text)
        text = text.replace("/private<TMP>", "<TMP>").replace("<DAOS_ROOT>/tla/", "<REPO>/")
        if text != original:
            log.write_text(text)
