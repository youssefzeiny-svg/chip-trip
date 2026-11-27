import random, itertools
from poker_ref import *

def C(s):  # "As" -> card int
    r="23456789TJQKA".index(s[0]); su="cdhs".index(s[1]); return su*13+r
def H(*xs): return [C(x) for x in xs]

# --- evaluator ordering tests
order = [
 H("2c","7d","9h","Js","Kc"),            # high card
 H("2c","2d","9h","Js","Kc"),            # pair
 H("2c","2d","9h","9s","Kc"),            # two pair
 H("2c","2d","2h","9s","Kc"),            # trips
 H("Ac","2d","3h","4s","5c"),            # wheel straight
 H("2c","3d","4h","5s","6c"),            # 6-high straight
 H("Tc","Jd","Qh","Ks","Ac"),            # broadway
 H("2c","7c","9c","Jc","Kc"),            # flush
 H("2c","2d","2h","9s","9c"),            # full house
 H("2c","2d","2h","2s","9c"),            # quads
 H("Ac","2c","3c","4c","5c"),            # steel wheel
 H("Tc","Jc","Qc","Kc","Ac"),            # royal
]
sc=[eval5(h) for h in order]
assert sc==sorted(sc) and len(set(sc))==len(sc), sc
assert [s>>20 for s in sc]==[0,1,2,3,4,4,4,5,6,7,8,8]
# kicker tests
assert eval5(H("As","Ad","Kc","7h","2d"))>eval5(H("As","Ad","Qc","7h","2d"))
assert eval5(H("As","Ad","Ks","Kd","2d"))>eval5(H("As","Ad","Qs","Qd","Kd"))
assert eval5(H("3s","3d","3c","Ad","Ah"))<eval5(H("4s","4d","4c","2d","2h"))
# 7-card: wheel inside 7, and best-of picks flush over straight
assert best_score(H("Ac","2d","3h","4s","9c","Kd","5h"))>>20==4
assert best_score(H("2c","7c","9c","Jc","Kc","Ad","As"))>>20==5
assert best_score(H("2c","2d","2h","9s","9c","9d","Kc"))>>20==6  # two trips -> full house
# chop: board plays
b=H("Tc","Jd","Qh","Ks","Ac")
assert best_score(b+H("2c","3d"))==best_score(b+H("4c","5d"))
print("evaluator ok")

# --- side pot unit test
t=Table(4,5,10,seed=1)
for i,st in enumerate([100,300,600,600]): t.sit(i,100+i,"p%d"%i,st)
total0=sum(s.stack for s in t.seats)
t.start_hand()
# force everyone all-in
guard=0
while t.phase!=WAITING:
    i=t.to_act; r=t.act(i,"allin"); assert r["ok"],r
    guard+=1; assert guard<50
assert sum(s.stack for s in t.seats)==total0
print("allin ok", [s.stack for s in t.seats], t.result["pots"])

# --- fuzz: chip conservation, termination, no negatives
rng=random.Random(42)
hands=0; showdowns=0; uncontested=0
for trial in range(3000):
    n=rng.randint(2,9)
    t=Table(n,rng.choice([1,5,25]),None or 0,seed=rng.random())
    t.big_blind=t.small_blind*2; t.min_raise=t.big_blind
    cash_out=0; stacks=[]
    for i in range(n):
        st=rng.choice([t.big_blind//2+1, 20, 100, 500, 1000, 3000])
        if rng.random()<0.15: continue
        t.sit(i,i,"p",st)
    total=sum(s.stack for s in t.seats)
    for h in range(rng.randint(1,12)):
        if not t.start_hand():
            break
        hands+=1; guard=0
        while t.phase!=WAITING:
            guard+=1; assert guard<500, "stuck"
            i=t.to_act; assert i>=0 and t.seats[i].in_hand and not t.seats[i].folded and not t.seats[i].all_in
            s=t.seats[i]; legal_call=t.current_bet-s.bet
            ch=rng.random()
            if rng.random()<0.03 and len([1 for x in t.seats if x.occupied and not x.leaving])>2:
                # someone leaves mid hand (maybe not the actor)
                j=rng.choice([k for k,x in enumerate(t.seats) if x.occupied and x.in_hand])
                t.stand(j); continue
            if ch<0.15: r=t.act(i,"fold")
            elif ch<0.55: r=t.act(i,"check" if legal_call<=0 else "call")
            elif ch<0.9:
                to=t.current_bet+max(t.min_raise,rng.randint(1,4)*t.min_raise)
                to=min(to,s.bet+s.stack); r=t.act(i,"raise",to)
                if not r["ok"]: r=t.act(i,"check" if legal_call<=0 else "call")
            else: r=t.act(i,"allin")
            if not r["ok"]:
                r=t.act(i,"fold")
            assert r["ok"],r
        for c in t.result["cashouts"]: cash_out+=c["amount"]
        if t.result["uncontested"]: uncontested+=1
        else: showdowns+=1
        # conservation
        assert sum(s.stack for s in t.seats)+cash_out==total, (sum(s.stack for s in t.seats),cash_out,total)
        assert all(s.stack>=0 for s in t.seats)
        assert sum(p["amount"] for p in t.result["pots"])>0
        # rebuy busted players now and then (changes total)
        for i,s in enumerate(t.seats):
            if s.occupied and s.stack==0 and rng.random()<0.5:
                t.rebuy(i,200); total+=200
print("fuzz ok: hands",hands,"showdowns",showdowns,"uncontested",uncontested)
