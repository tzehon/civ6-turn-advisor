import hashlib
import json
import sqlite3


def fingerprint(state):
    return hashlib.sha256(json.dumps(state,sort_keys=True,separators=(',',':')).encode()).hexdigest()

def obj(**properties):
    return {'type':'object','properties':properties,'required':list(properties),'additionalProperties':False}
STR={'type':'string'}
ROW=obj(id=STR,score={'type':'integer'},reason=STR,tradeoff=STR)
RANK=obj(rows={'type':'array','items':ROW},edge=STR,tipping=STR,priorities=STR)
CHAT=obj(answer=STR,goal=STR,priorities=STR)
RUBRIC="""Rank the most meaningful actions across this empire. Return five when five meaningful actions exist,
fewer when justified. Compatible moves are fine. Avoid filling slots with equivalent movement tiles.
For each use a legal ID, an integer comparative priority out of 100, a specific observable fact for
why now, and the main trade-off. Weigh urgency 30, strategic contribution 30, opportunity cost
of choosing differently 20, and cost of waiting 20. Reserve large gaps for consequential differences.
Use descending scores. Explain the edge over #2 and what evidence would flip a close decision.
On the opening turn compare founding immediately with specific reachable Settler moves, accounting for fresh water, visible tile yields, and losing a turn of city output. Only recommend founding where the engine supplies a settlement ID. Distinguish moving toward a possible site from founding there.
Consider End Turn when all worthwhile tasks are complete. Preserve the user's victory goal, or
infer a provisional plan if unset. Treat current and last-known sightings distinctly. When priorities
change, say which new evidence caused it. Read the game tools. Keep each field to one short sentence."""
def validate(result,choices):
    legal={c['id']:c for c in choices}
    rows=result['rows']
    if not isinstance(rows,list) or len(rows)>min(5,len(legal)) or (legal and not rows):
        raise ValueError('Invalid recommendation count')
    seen=set()
    prev=100
    out=[]
    for row in rows:
        key=row['id']
        score=row['score']
        if key not in legal or key in seen or type(score) is not int or not 0<=score<=prev:
            raise ValueError('Unavailable, duplicate or incorrectly scored choice')
        if not all(isinstance(row.get(k),str) and row[k].strip() for k in ('reason','tradeoff')):
            raise ValueError('Incomplete recommendation')
        seen.add(key)
        prev=score
        out.append({**row,'title':legal[key]['title']})
    if len(out)>1 and (not result['edge'].strip() or (out[0]['score']-out[1]['score']<=5 and not result['tipping'].strip())):
        raise ValueError('Missing comparison')
    return {**result,'rows':out}

class Journal:
    """Commit a model turn boundary before trusting its response; trim future history on load."""
    def __init__(self,path):
        self.db=sqlite3.connect(path)
        self.db.row_factory=sqlite3.Row
        self.db.executescript("""
        CREATE TABLE IF NOT EXISTS campaigns (campaign TEXT PRIMARY KEY, thread TEXT);
        CREATE TABLE IF NOT EXISTS events (n INTEGER PRIMARY KEY, campaign TEXT, token TEXT, turn INTEGER,
            digest TEXT, model_turn TEXT, view TEXT, goal TEXT, priorities TEXT, displayed TEXT);
        CREATE INDEX IF NOT EXISTS sequence ON events(campaign,n);
        """)

    def rows(self,campaign):
        return self.db.execute('SELECT * FROM events WHERE campaign=? ORDER BY n',(campaign,)).fetchall()

    def latest_checkpoint(self, campaign):
        return self.db.execute(
            "SELECT token, turn, goal, priorities FROM events "
            "WHERE campaign = ? ORDER BY n DESC LIMIT 1",
            (campaign,),
        ).fetchone()

    def cutoff(self, campaign, token, turn):
        last = self.latest_checkpoint(campaign)
        if last is None or turn > last["turn"]:
            return None
        if turn == last["turn"] and token == last["token"]:
            return None

        # A fresh load cannot identify which actions on this turn preceded the save.
        return self.db.execute(
            "SELECT n, model_turn FROM events WHERE campaign = ? AND turn >= ? "
            "ORDER BY n LIMIT 1",
            (campaign, turn),
        ).fetchone()

    def trim(self,campaign,n):
        with self.db:
            self.db.execute('DELETE FROM events WHERE campaign=? AND n>=?',(campaign,n))

    def view(self,state):
        rows=self.rows(state['campaign'])
        previous=json.loads(rows[-1]['view']) if rows else {}
        history=[]
        seen=set()
        for row in reversed(rows):
            for sight in json.loads(row['view']).get('sightings',[]):
                key=(sight['owner'],sight['unit'],sight['x'],sight['y'])
                if key not in seen and len(history)<32:
                    history.append(sight)
                    seen.add(key)
        decisions=[]
        for row in rows[-16:]:
            facts=json.loads(row['view'])
            item=(row['turn'],[(c['name'],c['queue']) for c in facts.get('cities',[])],facts.get('research'),facts.get('civic'))
            if not decisions or decisions[-1]!=item: decisions.append(item)
        return {**{k:v for k,v in state.items() if k!='choices'},
            'goal':rows[-1]['goal'] if rows else '', 'priorities':rows[-1]['priorities'] if rows else '',
            'last_known_sightings':history,'recent_observed_selections':decisions,
            'previous_state':{k:previous[k] for k in ('turn','cities','units','research','civic','gold') if k in previous}}

    def begin(self,state,token,digest,model_turn):
        view={k:v for k,v in state.items() if k!='choices'}
        previous = self.latest_checkpoint(state['campaign'])
        goal, plan = (previous['goal'], previous['priorities']) if previous else ('', '')
        with self.db:
            row=self.db.execute('INSERT INTO events (campaign,token,turn,digest,model_turn,view,goal,priorities) VALUES(?,?,?,?,?,?,?,?)',
             (state['campaign'],token,state['turn'],digest,model_turn,json.dumps(view),goal,plan))
        return row.lastrowid

    def commit(self,n,result,is_chat):
        with self.db:
            if is_chat:
                self.db.execute('UPDATE events SET goal=?,priorities=? WHERE n=?',(result['goal'],result['priorities'],n))
            else:
                self.db.execute('UPDATE events SET displayed=?,priorities=? WHERE n=?',(json.dumps(result),result['priorities'],n))
