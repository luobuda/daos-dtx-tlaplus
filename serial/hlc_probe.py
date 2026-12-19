"""Compare independent GURT HLC generators, without mocking physical time."""
from pathlib import Path
import os
repo = Path(__file__).resolve().parents[1]
daos = Path(os.environ.get("DAOS_ROOT", repo.parent / "daos")).expanduser().resolve()
import subprocess, tempfile,struct
root= daos
s=(root/'src/gurt/hlc.c').read_text()
src="""#include <assert.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <time.h>
#define ATOMIC _Atomic
#define atomic_compare_exchange(x,y,z) atomic_compare_exchange_strong(x,&(y),z)
#define D_ASSERTF(x,...) assert(x)
#define D_ASSERT assert
#define NSEC_PER_SEC 1000000000ULL
"""+s[s.index('#define D_HLC_NSEC'):s.index('int d_hlc_get_msg')]+"""
int main(void){
    for(int i=0;i<100000;i++){
        uint64_t value=d_hlc_get();
        fwrite(&value,sizeof(value),1,stdout);
    }
}
"""
with tempfile.TemporaryDirectory() as d:
    p=Path(d)
    (p/'probe.c').write_text(src)
    subprocess.run(['cc','-O2','-std=c11','probe.c','-o','probe'],cwd=d,check=True)
    files=[(p/str(i)).open('w+b') for i in range(2)]
    procs=[subprocess.Popen(['./probe'],cwd=d,stdout=f) for f in files]
    vals=[]
    for proc,f in zip(procs,files):
        if proc.wait(): raise RuntimeError('probe failed')
        f.seek(0)
        v=struct.unpack('=100000Q',f.read())
        f.close()
        assert all(a<b for a,b in zip(v,v[1:]))
        vals.append(v)
    same=set(vals[0]) & set(vals[1])
    print('two independent processes, 100000 samples each, strictly increasing in each process')
    print('common HLC values:',len(same),'first:',hex(min(same)) if same else 'none')
