"""Quantifier-free induction obligations with arbitrary integer parameters.
No bound on the number of other readers, keys, or colliding cache records.
This checks the specified transition abstraction, not a C refinement proof.
"""
from z3 import *
def check(name, assumptions, claim, expect=unsat):
    s=Solver()
    s.add(*assumptions)
    s.add(Not(claim))
    outcome=s.check()
    if outcome!=expect: raise RuntimeError((name,outcome,s.model() if outcome==sat else ''))
    print(name, outcome, 'counterexample' if outcome==sat else 'proved')
def mx(a,b):return If(a>b,a,b)
# Watch key k, reader epoch r, any other transaction w writing k.
# p and n are the positive timestamp and bucket (zero if absent).
# c is version read (0 means initial); earlier committed w must be <= c.
# t is writer state 0=unprepared 1=prepared 2=committed 3=aborted.
r,w,c,p,n,t,x=Ints('r w c positive negative writerState other')
def inv(p,n,t):
    return And(mx(p,n)>=r,Implies(w<r,And(t!=1,Implies(t==2,w<=c))))
domain=[r>0,w>0,w!=r,c>=0,c<r,p>=0,n>=0,t>=0,t<=3,x>=0]
# Atomic successful snapshot at r chooses latest eligible committed version
# and excludes unresolved earlier prepares. Check both hit and negative read.
pre=domain+[Or(w>r,t!=1),Implies(And(t==2,w<r),w<=c)]
check('read/hit',pre,inv(mx(p,r),n,t))
check('read/miss',pre,inv(p,mx(n,r),t))
stable=domain+[inv(p,n,t)]
for name,P,N,T,guards in [
    ('read again',mx(p,x),n,t,[]),
    ('collision or unrelated eviction',p,mx(n,x),t,[]),
    ('evict to bucket or global',0,mx(p,n),t,[]),
    ('refill/negative upgrade',n,n,t,[p==0]),
    ('prepare',p,n,1,[t==0,w>=mx(p,n)]),
    ('commit',p,n,2,[t==1]),
    ('abort',p,n,3,[t!=2]),
    ('unrelated action',p,n,t,[])]:
    check(name,stable+guards,inv(P,N,T))
check('no retroactive committed version',stable+[t==2,w<r],w<=c)
check('drop-on-eviction control',stable,inv(0,n,t),sat)
check('skip-prepare-guard control',stable+[t==0],inv(p,n,1),sat)
# Top-two distinct writes. Every actual historical write is high or <= second.
h,l,z,bound=Ints('high second write bound')
def add(h,l,x):
    return mx(h,x),If(x==h,l,mx(l,If(x>h,h,x)))
def covers(h,l,z):return Or(z==h,z<=l)
def ordered(h,l):return And(l>=0,h>=l,Or(h==0,h>l))
a,b=add(h,l,x)
check('top2 insert',[ordered(h,l),x>=0],And(ordered(a,b),covers(a,b,x)))
check('top2 retain',[ordered(h,l),x>=0,covers(h,l,z)],covers(a,b,z))
j,k=Ints('srcHigh srcSecond')
for i,(first,second) in enumerate([(j,k),(k,j)]):
    a,b=add(h,l,first)
    a,b=add(a,b,second)
    check('top2 merge order '+str(i),[ordered(h,l),ordered(j,k),
        Or(covers(h,l,z),covers(j,k,z))],And(ordered(a,b),covers(a,b,z)))
check('uncertain write cannot hide',[ordered(h,l),r>0,z>r,z<=bound,covers(h,l,z)],
      And(bound>r,r<h,Or(r<l,bound>=h)))
# Equal-epoch collision: check a proposed MULTI marker (0 not a legal owner).
a,b,writer=Ints('ownerA ownerB writer')
# Bucket owner a, evicted owner b at the same epoch. A reload returns
# the bucket owner. Any different writer must be rejected for BOTH reads.
def merge(dest,src,multi):
    return If(And(dest!=src,multi),0,dest)
def safe(owner):
    allow=And(owner>0,writer==owner)
    return Implies(allow,And(writer==a,writer==b))
check('equal epoch merge on master',[a>0,b>0,writer>0],safe(merge(a,b,False)),sat)
check('equal epoch merge with multi',[a>=0,b>=0,writer>0],safe(merge(a,b,True)))
# For an arbitrary covered reader, repeated merges may never convert
# a protected different-XID write into an allowed write.
reader=Int('reader')
for i,side in enumerate([a,b]):
    check('equal epoch multi induction '+str(i),[a>=0,b>=0,reader>0,
          Or(side==0,side==reader)],Or(merge(a,b,True)==0,merge(a,b,True)==reader))
