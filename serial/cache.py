from pathlib import Path
import os
repo = Path(__file__).resolve().parents[1]
daos = Path(os.environ.get("DAOS_ROOT", repo.parent / "daos")).expanduser().resolve()
jar = Path(os.environ.get("TLA2TOOLS_JAR", daos / "tla2tools.jar")).expanduser().resolve()
import re, subprocess, tempfile
from candidate import multi_reader,patch
here=Path(__file__).resolve().parent
src= daos/'src'
vos=src/'vos'
with tempfile.TemporaryDirectory() as d:
    p=Path(d)
    parts=[(here/'shim.h').read_text(),(src/'include/gurt/list.h').read_text()]
    for f in ['lru_array.h','lru_array.c','vos_ts.h','vos_ts.c']:
        s=(vos/f).read_text()
        parts.append(re.sub(r'^#include .*','',s,flags=re.M))
    h=(src/'gurt/hash.c').read_text()
    parts.extend(re.findall(r'^#define MUR_\w+.*',h,re.M))
    parts.append(re.search(r'^#define BTR_MUR_SEED.*',(src/'include/daos/btree.h').read_text(),re.M)[0])
    parts.append('uint64_t '+re.search(r'^d_hash_murmur64\(.*?^\}',h,re.M|re.S)[0])
    parts.append((here/'pressure.c').read_text())
    (here/'experiment.diff').write_text(patch((vos/'vos_ts.c').read_text()))
    for test in [0,1]:
        print("MULTI candidate" if test else "master",flush=True)
        unit='\n'.join(parts)
        if test: unit=multi_reader(unit)
        (p/'run.c').write_text(unit)
        subprocess.run(['cc','-O1','-std=gnu11',f'-DMULTI={test}','-fsanitize=undefined','-fno-sanitize-recover=all','run.c','-o','run'],cwd=p,check=True)
        data=subprocess.check_output(['./run'],cwd=p,text=True)
        print(data,end='',flush=True)
        rows=re.findall(r'^ORDER (\d{4}) (\d) (\d)',data,re.M)
        assert len(set(o for o,a,b in rows))==len(rows)==24
        cases=[]
        for order,a,b in rows:
            seq=','.join('"'+ 'SXDY'[int(k)] + '"' for k in order)
            ids=','.join('"'+i+'"' for i,val in [('A',a),('B',b)] if val=='1')
            cases.append('<<'+seq+'>> -> {'+ids+'}')
        mode='multi' if test else 'master'
        print(mode,'both writes admitted',sum(a==b=='1' for _,a,b in rows),'of 24')
        (p/'EqualEpoch.tla').write_text((here.parent/'EqualEpoch.tla').read_text())
        (p/'Compare.tla').write_text("""---- MODULE Compare ----
EXTENDS EqualEpoch
Oracle == [o \\in {v.order} |-> CASE """ + '\n [] '.join('o = '+row for row in cases)+"""]
Matches == (v.accepted \\cup v.rejected = Tx) => v.accepted = Oracle[v.order]
====
""")
        (p/'Compare.cfg').write_text(f'CONSTANT Mode = "{mode}"\nINIT Init\nNEXT Next\nINVARIANT Matches\nCHECK_DEADLOCK FALSE\n')
        proc=subprocess.run(['java','-XX:+UseParallelGC','-cp',str(jar),'tlc2.TLC','-workers','1','-noGenerateSpecTE','Compare'],cwd=p,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True)
        (here/'logs'/('compare-'+mode+'.log')).write_text(proc.stdout)
        if proc.returncode or 'Model checking completed. No error' not in proc.stdout: raise RuntimeError(proc.stdout[-800:])
