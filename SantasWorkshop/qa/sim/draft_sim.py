# Coarse pacing sim for Santa's Workshop Tycoon. Rates in items/sec.
import random
random.seed(1)
TOYS=[("Train",5),("Teddy",8),("RockingHorse",12),("Robot",18),("Plane",26),("JackBox",38)]
DROP=[(0,3.0,1),(30,2.6,1),(90,2.6,2),(200,2.3,2),(450,2.3,3),(900,2.0,3),(1800,2.0,4),(3500,1.8,4),(7000,1.8,5),(13000,1.6,5),(25000,1.6,6)]
def avgval(n):
    w=[i+1 for i in range(n)]; return sum(TOYS[i][1]*w[i] for i in range(n))/sum(w)
# progression items: name, cost, prerequisite fn
S=dict(drop=0,checker=0,repair=0,magic=0,wrap=0,turnerElf=0,wrapUp=0,sort=0,wrapElf=0,sortUp=0,load=0,sortElf=0,bays=0,loadElf=0,
       wraps=0,sorts=0,loads=0,money=0.0,t=0.0,filled=[0,0,0,0])
WRAPUP=[600,1500,3000,6000]; SORTUP=[4000,7000,11000]; BAYS=[0,20000,35000,55000]
CAP=30
def options():
    o=[]
    if S['drop']<10: o.append(('drop',DROP[S['drop']+1][0]))
    if S['drop']>=1 and not S['checker']: o.append(('checker',50))
    if S['checker'] and S['drop']>=2 and not S['repair']: o.append(('repair',150))
    if S['repair'] and S['drop']>=3 and not S['magic']: o.append(('magic',350))
    if S['magic'] and not S['wrap']: o.append(('wrap',700))
    if S['wrap'] and S['wraps']>=5 and not S['turnerElf']: o.append(('turnerElf',300))
    if S['wrap'] and S['wrapUp']<4: o.append(('wrapUp',WRAPUP[S['wrapUp']]))
    if S['turnerElf'] and not S['sort']: o.append(('sort',3500))
    if S['sort'] and S['sorts']>=5 and not S['wrapElf']: o.append(('wrapElf',2000))
    if S['sort'] and S['sortUp']<3: o.append(('sortUp',SORTUP[S['sortUp']]))
    if S['wrapElf'] and not S['load']: o.append(('load',12000))
    if S['load'] and S['loads']>=5 and not S['sortElf']: o.append(('sortElf',8000))
    if S['load'] and S['bays']<4 and (S['bays']<2 or S['sortUp']>=S['bays']-1): o.append(('bays',BAYS[S['bays']]))
    if S['sortElf'] and S['bays']>=2 and S['loads']>=20 and not S['loadElf']: o.append(('loadElf',25000))
    return o
def buy():
    o=options()
    if not o: return
    # priority: progression first by cheapest
    o.sort(key=lambda x:x[1])
    n,c=o[0]
    if S['money']>=c:
        S['money']-=c
        if n=='load': S['load']=1; S['bays']=1
        elif n in('drop','wrapUp','sortUp','bays'): S[n]+=1
        else: S[n]=1
        print(f"{S['t']/60:6.1f} min  bought {n:10s} for {c:>6}  money left {S['money']:.0f}")
dt=0.5; acc=0.0
while S['t']<4*3600:
    buy()
    interval=DROP[S['drop']][1]
    supply=1/interval
    # manual stations: which jobs are manual?
    jobs=['turn']
    if S['wrap']: jobs.append('wrap')
    if S['sort']: jobs.append('sort')
    if S['load']: jobs.append('load')
    elfs={'turn':S['turnerElf'],'wrap':S['wrapElf'],'sort':S['sortElf'],'load':S['loadElf']}
    manual=[j for j in jobs if not elfs[j]]
    # player rate per job (items/sec) if dedicated; shared -> time split plus walking overhead
    prate={'turn':1/0.8,'wrap':1/2.0,'sort':1/0.8,'load':1/1.0}
    erate={'turn':1/1.0,'wrap':1/(1.6*(0.7 if S['wrapUp']>=3 else 1)),'sort':1/(0.9*(0.7 if S['sortUp']>=3 else 1)),'load':1/0.8}
    caps=[supply]
    if manual:
        # harmonic split with 20% walking overhead when >1 manual jobs
        tot=sum(1/prate[j] for j in manual)*(1.25 if len(manual)>1 else 1)
        caps.append(1/tot)
    for j in jobs:
        if elfs[j]: caps.append(erate[j])
    rate=min(caps)
    v=avgval(DROP[S['drop']][2])
    dmg=0.25
    q=(1-dmg)+dmg*(1 if S['repair'] else 0.5 if S['checker'] else 0.25)
    v*=q*(1.5 if S['magic'] else 1)
    if S['wrap']: v*=2*(1.25 if S['wrapUp']>=2 else 1)*(1.25 if S['wrapUp']>=4 else 1)
    if S['sort']: v*=1.5
    n=rate*dt
    if S['load']:
        # fraction of gifts going to owned bays (colors = 2 + sortUp (max 4)); bays owned
        colors=min(2+S['sortUp'],4) if S['sortUp']<3 else 4
        colors=min(2+min(S['sortUp'],2),4)
        open_bays=[b for b in range(S['bays']) if S['filled'][b]<CAP]
        fb=len(open_bays)/colors
        for b in open_bays: S['filled'][b]=min(CAP,S['filled'][b]+n/colors)
        S['money']+=n*(fb*v*1.5+(1-fb)*v); S['loads']+=n*fb
    else:
        S['money']+=n*v
    if S['wrap']: S['wraps']+=n
    if S['sort']: S['sorts']+=n
    S['t']+=dt
    if S['bays']==4 and all(f>=CAP for f in S['filled']):
        print(f"ENDING at {S['t']/60:.1f} min"); break
print("value/gift at end", round(v,1), "rate", round(rate,2))
