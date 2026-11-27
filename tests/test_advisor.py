import json
from pathlib import Path
import tempfile
import unittest
from xml.etree import ElementTree
from bridge import lua_text
from companion import Advisor
from decisions import Journal,fingerprint,validate
from mcp_game import dispatch

ROOT=Path(__file__).resolve().parents[1]
SAMPLE=json.loads((ROOT/'tests/ottawa.json').read_text())
def ranking(s):
    return {'rows':[dict(id=c['id'],score=94-i*3,reason=c['fact'],tradeoff='Defers another legal choice.') for i,c in enumerate(s['choices'][:5])],
            'edge':'An idle queue loses production.', 'tipping':'A visible threat favors defense.', 'priorities':'Explore.'}

class Checks(unittest.TestCase):
    def test_counts_and_scores(self):
        for n in range(6):
            state={**SAMPLE,'choices':SAMPLE['choices'][:n]}
            valid=validate(ranking(state),state['choices'])
            self.assertEqual(len(valid['rows']),n)
            self.assertEqual([r['title'] for r in valid['rows']],[c['title'] for c in state['choices']])

    def test_stale_and_malformed(self):
        for key,value in [('id','unreachable'),('id','scout'),('score',101),('score',True),('score',99),('reason','')]:
            r=ranking(SAMPLE)
            r['rows'][1][key]=value
            with self.assertRaises(ValueError): validate(r,SAMPLE['choices'])
        r=ranking(SAMPLE)
        with self.assertRaises(ValueError): validate(r,SAMPLE['choices'][1:])

    def test_tools(self):
        with tempfile.TemporaryDirectory() as d:
            p=Path(d)/'packet'
            p.write_text(json.dumps({'campaign_view':{'turn':1},'shown_list':ranking(SAMPLE),'legal_choices':SAMPLE['choices']}))
            catalog=dispatch({'method':'tools/list'},p)['tools']
            self.assertEqual(len(catalog),3)
            msg={'method':'tools/call','params':{'name':'shown_list'}}
            self.assertEqual(json.loads(dispatch(msg,p)['content'][0]['text'])['rows'][0]['id'],'scout')
            for params in ({'name':'run_lua'},{'name':'legal_choices','arguments':{'path':'somewhere'}}):
                with self.assertRaises(ValueError): dispatch({**msg,'params':params},p)
        self.assertRegex(lua_text('")\n世界'),r'^"(\\[0-9]{3})+"$')

    def test_ui_manifest_and_controls(self):
        import re
        xml=ElementTree.parse(ROOT/'mod/TurnAdvisor.xml')
        lua=(ROOT/'mod/TurnAdvisor.lua').read_text()
        ids={x.get('ID') for x in xml.iter()}
        self.assertTrue(set(re.findall(r'Controls\.(\w+)',lua))<=ids)
        manifest=ElementTree.parse(ROOT/'mod/TurnAdvisor.modinfo')
        for f in manifest.findall('.//File'): self.assertTrue((ROOT/'mod'/f.text).is_file())
        mutators=r'\b(RequestOperation|RequestCommand|RequestPlayerOperation|RequestAction|SetProperty|ForceEndTurn)\b'
        self.assertNotRegex((ROOT/'mod/AdvisorState.lua').read_text(),mutators)
        before, dispatch=lua.split('local function submit(c)')
        _,after=dispatch.split('local function lockActions(locked)')
        self.assertNotRegex(before+after,mutators)
        self.assertEqual(lua.count('pcall(submit,'),1)

    def test_timeline_and_exact_list(self):
        j=Journal(':memory:')
        for turn in (1,2,2,3):
            state={**SAMPLE,'turn':turn}
            n=j.begin(state,'first',fingerprint(state),f'model-{turn}')
            j.commit(n,validate(ranking(SAMPLE),SAMPLE['choices']),False)
        self.assertIsNone(j.cutoff(SAMPLE['campaign'], 'first', 3))
        self.assertIsNone(j.cutoff(SAMPLE['campaign'], 'reloaded', 4))
        self.assertIsNone(j.cutoff('other-campaign', 'reloaded', 2))
        self.assertEqual(j.cutoff(SAMPLE['campaign'], 'reloaded', 3)['n'], 4)
        cut = j.cutoff(SAMPLE['campaign'], 'reloaded', 2)
        self.assertEqual(cut['n'],2)
        j.trim(SAMPLE['campaign'],cut['n'])
        self.assertEqual([r['turn'] for r in j.rows(SAMPLE['campaign'])],[1])
        j.db.close()

class Replay(unittest.IsolatedAsyncioTestCase):
    async def test_model_chat_list_and_campaign_rollback(self):
        class App:
            def __init__(self): self.calls=[]
            async def thread(self,tid=None): return tid or 'campaign-thread'
            async def call(self,method,params): self.calls.append((method,params))
            def packet(self,view,choices,shown): self.view,self.shown=view,shown
            async def turn(self,tid,prompt,schema,started):
                started(str(self.view['turn']))
                if 'answer' in schema['properties']:
                    return json.dumps({'answer':self.shown['rows'][0]['title'],'goal':'Science','priorities':'Research'})
                return json.dumps(ranking(SAMPLE))
        j=Journal(':memory:')
        app=App()
        a=Advisor(app,j)
        s={'token':'game-1','revision':1}
        n,r=await a.decision(SAMPLE,s)
        j.commit(n,r,False)
        changed={**SAMPLE,'turn':2}
        chat={**s,'request':{'list':n,'text':'Why #1?'}}
        event,reply=await a.decision(changed,chat)
        self.assertEqual(reply['answer'],'Build Scout in Ottawa')
        j.commit(event,reply,True)
        self.assertEqual(j.view(changed)['goal'],'Science')
        await a.prepare(SAMPLE,{'token':'game-2'})
        self.assertEqual(app.calls[-1][0],'thread/revert')
        self.assertEqual(j.view(SAMPLE)['goal'],'')
        j.db.close()

if __name__=='__main__': unittest.main()
