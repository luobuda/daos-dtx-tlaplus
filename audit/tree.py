"""Full tracked-tree scan, including production sources outside src/dtx."""
import subprocess,hashlib,re
from pathlib import Path
import os
repo = Path(__file__).resolve().parents[1]
daos = Path(os.environ.get("DAOS_ROOT", repo.parent / "daos")).expanduser().resolve()
here=Path(__file__).resolve().parent
root= daos
needle=re.compile(rb'(?i)\b(?:\w*dtx\w*|\w*cpd\w*|vos_ts_\w+|dth_\w+|dc_tx_\w+|vos_ilog_\w+|bio_iod_wait)\b')
files=subprocess.check_output(['git','ls-tree','-r','-z','HEAD'],cwd=root).split(b'\0')
p=subprocess.Popen(['git','cat-file','--batch'],cwd=root,stdin=subprocess.PIPE,stdout=subprocess.PIPE)
all_count=src_count=hits=0
with (here/'tree.tsv').open('w') as out:
    print('path\tgit_id\tbytes\tlines\tmatched_terms',file=out)
    for row in files:
        if not row:continue
        attr,name=row.split(b'\t',1)
        _,kind,oid=attr.split()
        if kind!=b'blob':continue
        p.stdin.write(oid+b'\n');p.stdin.flush()
        size=int(p.stdout.readline().split()[-1]);data=p.stdout.read(size)
        assert len(data)==size and p.stdout.read(1)==b'\n'
        terms=len(needle.findall(data)) if b'\0' not in data else 0
        print(name.decode(),oid.decode(),size,data.count(b'\n'),terms,sep='\t',file=out)
        all_count+=1;src_count+=name.endswith((b'.c',b'.h'));hits+=terms>0
p.stdin.close();assert p.wait()==0
print('tracked blobs',all_count,'C/H',src_count,'symbol candidates',hits)
