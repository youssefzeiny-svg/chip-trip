# Python reference mirror of the GDScript engine. Used ONLY to test the algorithms.
import random

WAITING, PREFLOP, FLOP, TURN, RIVER = 0, 1, 2, 3, 4
CATS = ["High Card","Pair","Two Pair","Three of a Kind","Straight","Flush","Full House","Four of a Kind","Straight Flush"]

def rank_of(c): return c % 13 + 2
def suit_of(c): return c // 13

def eval5(cards):
    ranks = sorted([rank_of(c) for c in cards], reverse=True)
    suits = {suit_of(c) for c in cards}
    counts = {}
    for r in ranks: counts[r] = counts.get(r, 0) + 1
    is_flush = len(suits) == 1
    straight_high = 0
    if len(counts) == 5:
        if ranks[0] - ranks[4] == 4: straight_high = ranks[0]
        elif ranks[0] == 14 and ranks[1] == 5: straight_high = 5
    groups = sorted(([counts[r], r] for r in counts), key=lambda g: (-g[0], -g[1]))
    ordered = [g[1] for g in groups]
    s0 = groups[0][0]
    s1 = groups[1][0] if len(groups) > 1 else 0
    if straight_high and is_flush: cat, tb = 8, [straight_high]
    elif s0 == 4: cat, tb = 7, ordered
    elif s0 == 3 and s1 == 2: cat, tb = 6, ordered
    elif is_flush: cat, tb = 5, ranks
    elif straight_high: cat, tb = 4, [straight_high]
    elif s0 == 3: cat, tb = 3, ordered
    elif s0 == 2 and s1 == 2: cat, tb = 2, ordered
    elif s0 == 2: cat, tb = 1, ordered
    else: cat, tb = 0, ranks
    score = cat
    for i in range(5):
        score = (score << 4) | (tb[i] if i < len(tb) else 0)
    return score

def best_score(cards):
    n = len(cards); best = -1
    for a in range(0, n-4):
     for b in range(a+1, n-3):
      for c in range(b+1, n-2):
       for d in range(c+1, n-1):
        for e in range(d+1, n):
            s = eval5([cards[a],cards[b],cards[c],cards[d],cards[e]])
            if s > best: best = s
    return best

class Seat:
    def __init__(self): self.clear()
    def clear(self):
        self.occupied=False; self.player_id=0; self.name=""; self.stack=0
        self.hole=[]; self.bet=0; self.total_in=0
        self.folded=False; self.all_in=False; self.sitting_out=False
        self.has_acted=False; self.raise_locked=False; self.in_hand=False; self.leaving=False

class Table:
    def __init__(self, num_seats=6, sb=5, bb=10, min_buy=100, max_buy=1000, seed=None):
        self.num_seats=num_seats; self.small_blind=sb; self.big_blind=bb
        self.min_buy_in=min_buy; self.max_buy_in=max_buy
        self.seats=[Seat() for _ in range(num_seats)]
        self.rng=random.Random(seed)
        self.phase=WAITING; self.button=-1; self.board=[]; self.deck=[]
        self.current_bet=0; self.min_raise=bb; self.to_act=-1
        self.hand_id=0; self.result={}

    # ---- seating
    def sit(self, i, pid, name, buy_in):
        s=self.seats[i]
        if s.occupied: return False
        s.clear(); s.occupied=True; s.player_id=pid; s.name=name; s.stack=buy_in
        return True
    def rebuy(self, i, amount):
        s=self.seats[i]
        if not s.occupied or s.stack>0 or (self.phase!=WAITING and s.in_hand): return False
        s.stack=amount; s.sitting_out=False; return True
    def stand(self, i):
        s=self.seats[i]
        if not s.occupied: return 0
        if self.phase!=WAITING and s.in_hand:
            s.leaving=True
            if not s.folded:
                if i==self.to_act: self.act(i,"fold")
                else:
                    s.folded=True; s.has_acted=True; self._check_progress()
            return -1
        cash=s.stack; s.clear(); return cash

    # ---- helpers
    def _can_act(self,s): return s.in_hand and not s.folded and not s.all_in
    def _live(self): return [i for i,s in enumerate(self.seats) if s.in_hand and not s.folded]
    def _needs_action(self,s): return self._can_act(s) and ((not s.has_acted) or s.bet<self.current_bet)
    def _next_where(self, start, pred):
        n=self.num_seats
        for k in range(1,n+1):
            i=(start+k)%n
            if pred(self.seats[i]): return i
        return -1
    def pot_total(self): return sum(s.total_in for s in self.seats)
    def _put(self,s,n):
        s.stack-=n; s.bet+=n; s.total_in+=n
        if s.stack==0: s.all_in=True
    def _draw(self): return self.deck.pop()
    def _shuffle(self):
        self.deck=list(range(52))
        for i in range(51,0,-1):
            j=self.rng.randint(0,i); self.deck[i],self.deck[j]=self.deck[j],self.deck[i]

    def can_start(self):
        return self.phase==WAITING and sum(1 for s in self.seats if s.occupied and not s.sitting_out and s.stack>0)>=2

    def start_hand(self):
        if not self.can_start(): return False
        for s in self.seats:
            s.hole=[]; s.bet=0; s.total_in=0; s.folded=False; s.all_in=False
            s.has_acted=False; s.raise_locked=False
            s.in_hand = s.occupied and not s.sitting_out and s.stack>0
        self.hand_id+=1; self.result={}; self.board=[]; self._shuffle()
        self.button=self._next_where(self.button if self.button>=0 else self.num_seats-1, lambda s:s.in_hand)
        n_in=sum(1 for s in self.seats if s.in_hand)
        if n_in==2:
            sb=self.button; bb=self._next_where(sb, lambda s:s.in_hand)
        else:
            sb=self._next_where(self.button, lambda s:s.in_hand); bb=self._next_where(sb, lambda s:s.in_hand)
        self._put(self.seats[sb], min(self.small_blind,self.seats[sb].stack))
        self._put(self.seats[bb], min(self.big_blind,self.seats[bb].stack))
        self.current_bet=max(s.bet for s in self.seats); self.min_raise=self.big_blind
        for _ in range(2):
            for s in self.seats:
                if s.in_hand: s.hole.append(self._draw())
        self.phase=PREFLOP
        self.to_act=self._next_where(bb, self._needs_action)
        self._check_progress()
        return True

    def _round_complete(self):
        actors=[s for s in self.seats if self._can_act(s)]
        if len(actors)==0: return True
        if len(actors)==1: return actors[0].bet>=self.current_bet
        return not any(self._needs_action(s) for s in actors)

    def _check_progress(self):
        if self.phase==WAITING: return
        live=self._live()
        if len(live)==1: self._award_uncontested(live[0]); return
        if self._round_complete(): self._end_street(); return
        if self.to_act==-1 or not self._needs_action(self.seats[self.to_act]):
            self.to_act=self._next_where(self.to_act if self.to_act>=0 else self.button, self._needs_action)
            if self.to_act==-1: self._end_street()

    def _end_street(self):
        for s in self.seats: s.bet=0; s.has_acted=False; s.raise_locked=False
        self.current_bet=0; self.min_raise=self.big_blind
        while True:
            if self.phase==RIVER: self._showdown(); return
            self.phase+=1
            self._draw()
            for _ in range(3 if self.phase==FLOP else 1): self.board.append(self._draw())
            actors=[s for s in self.seats if self._can_act(s)]
            if len(actors)>=2:
                self.to_act=self._next_where(self.button, self._needs_action); return
        
    def act(self, i, action, amount=0):
        if self.phase==WAITING or i!=self.to_act: return {"ok":False,"error":"Not your turn"}
        s=self.seats[i]; to_call=self.current_bet-s.bet
        if action=="allin" and s.bet+s.stack<=self.current_bet: action="call"
        if action=="fold":
            s.folded=True; s.has_acted=True
        elif action=="check":
            if to_call>0: return {"ok":False,"error":"Cannot check"}
            s.has_acted=True
        elif action=="call":
            if to_call<=0: return {"ok":False,"error":"Nothing to call"}
            self._put(s,min(to_call,s.stack)); s.has_acted=True
        elif action in ("raise","allin"):
            if action=="allin": amount=s.bet+s.stack
            if s.raise_locked: return {"ok":False,"error":"Betting was not reopened"}
            if amount<=self.current_bet: return {"ok":False,"error":"Raise must exceed current bet"}
            needed=amount-s.bet
            if needed>s.stack: return {"ok":False,"error":"Not enough chips"}
            size=amount-self.current_bet; is_all=(needed==s.stack)
            if size<self.min_raise and not is_all: return {"ok":False,"error":"Raise too small"}
            self._put(s,needed); self.current_bet=amount
            if size>=self.min_raise:
                self.min_raise=size
                for o in self.seats:
                    if o is not s and self._can_act(o): o.has_acted=False; o.raise_locked=False
            else:
                for o in self.seats:
                    if o is not s and self._can_act(o) and o.has_acted: o.raise_locked=True
            s.has_acted=True
        else: return {"ok":False,"error":"Unknown action"}
        self.to_act=self._next_where(i, self._needs_action)
        self._check_progress()
        return {"ok":True}

    # ---- pots
    def _build_pots(self):
        contrib=[s for s in self.seats if s.in_hand and s.total_in>0]
        levels=sorted({s.total_in for s in contrib}); pots=[]; prev=0
        for L in levels:
            amount=sum(min(s.total_in,L)-min(s.total_in,prev) for s in contrib)
            elig=[i for i,s in enumerate(self.seats) if s.in_hand and not s.folded and s.total_in>=L]
            if not elig:
                if pots: pots[-1]["amount"]+=amount
            else: pots.append({"amount":amount,"eligible":elig})
            prev=L
        return pots

    def _showdown(self):
        scores={i:best_score(self.seats[i].hole+self.board) for i in self._live()}
        pots_out=[]
        for p in self._build_pots():
            best=max(scores[i] for i in p["eligible"])
            winners=[i for i in p["eligible"] if scores[i]==best]
            winners.sort(key=lambda i:(i-self.button-1)%self.num_seats)
            share=p["amount"]//len(winners); rem=p["amount"]-share*len(winners)
            for k,w in enumerate(winners): self.seats[w].stack+=share+(1 if k<rem else 0)
            pots_out.append({"amount":p["amount"],"winners":winners,"hand":CATS[best>>20]})
        reveal={i:list(self.seats[i].hole) for i in scores}
        self._finish({"uncontested":False,"pots":pots_out,"reveal":reveal,"board":list(self.board)})

    def _award_uncontested(self, i):
        seat=self.seats[i]; total=self.pot_total(); seat.stack+=total
        self._finish({"uncontested":True,"pots":[{"amount":total,"winners":[i],"hand":""}],"reveal":{},"board":list(self.board)})

    def _finish(self, result):
        cash=[]
        for i,s in enumerate(self.seats):
            if not s.occupied: continue
            if s.leaving:
                cash.append({"player_id":s.player_id,"seat":i,"amount":s.stack}); s.clear()
            elif s.stack==0: s.sitting_out=True
        result["cashouts"]=cash
        self.result=result; self.phase=WAITING; self.to_act=-1; self.current_bet=0
