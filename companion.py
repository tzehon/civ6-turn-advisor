import asyncio
import contextlib
import fcntl
import json
from pathlib import Path
import tempfile
import sys
from bridge import Bridge,lua_text
from decisions import CHAT,RANK,RUBRIC,Journal,fingerprint,validate
from runtime import Runtime
from preferences import Preferences

DATA=Path.home()/'Library/Application Support/Civ6 Turn Advisor'


def visible(text):
    # Strip Civ text markup in model prose. String interpolation into Lua is separately byte-escaped.
    return str(text).replace('[','(').replace(']',')')[:1400]

def lua_data(value):
    if isinstance(value,str): return lua_text(value)
    if type(value) is int: return str(value)
    if isinstance(value,list): return '{'+','.join(lua_data(v) for v in value)+'}'
    if isinstance(value,dict): return '{'+','.join('['+lua_text(k)+']='+lua_data(v) for k,v in value.items())+'}'
    if value is None: return 'nil'
    raise TypeError('Unsupported panel settings value')


class Panel(Bridge):
    async def status(self):
        raw=await self._value('a.Status and a.Status()')
        return json.loads(raw) if raw else None

    async def settings(self,status,preferences):
        change=status.get('change')
        error=''
        if change:
            try: preferences.update(change)
            except ValueError as exc: error=str(exc)
        args=[status['token'],change['id'] if change else 0,preferences.menu(),preferences.window,error]
        return await self._value('a.Settings('+','.join(lua_data(v) for v in args)+')')=='true'

    async def snapshot(self,status):
        token=lua_text(status['token'])
        size=status['bytes']
        data=bytearray()
        for offset in range(0,size,1200):
            chunk=await self._value(f"a.Chunk({token},{status['revision']},{offset+1},1200)")
            if not chunk: return None
            data.extend(bytes.fromhex(chunk))
        if len(data)!=size: raise ValueError('Incomplete game snapshot')
        return json.loads(data)

    async def deliver(self,status,n,result,chat):
        head=f"{lua_text(status['token'])},{status['revision']}"
        if chat:
            expr=f"a.Message({head},{status['request']['id']},{lua_text(visible(result['answer']))})"
        else:
            rows=[]
            for r in result['rows']:
                fields=[key+'='+lua_text(visible(r[key])) for key in ('id','reason','tradeoff')]
                fields.append('score='+str(r['score']))
                rows.append('{'+','.join(fields)+'}')
            edge=' '.join(visible(result[k]) for k in ('edge','tipping') if result[k])
            expr=f"a.Rank({head},{n},{{"+','.join(rows)+'},'+lua_text(edge)+')'
        return await self._value(expr)=='true'

    async def notice(self,status,msg):
        await self._value(f"a.Notice({lua_text(status['token'])},{status['revision']},{lua_text(msg)})")

class Advisor:
    def __init__(self,app,journal):
        self.app=app
        self.j=journal
        self.thread_id=None
        self.campaign=None

    async def prepare(self,state,status):
        name=state['campaign']
        db=self.j.db
        if name!=self.campaign:
            row=db.execute('SELECT thread FROM campaigns WHERE campaign=?',(name,)).fetchone()
            self.thread_id=await self.app.thread(row['thread'] if row else None)
            with db:
                db.execute('INSERT OR REPLACE INTO campaigns VALUES(?,?)',(name,self.thread_id))
            self.campaign=name
        cut=self.j.cutoff(name,status['token'],state['turn'],fingerprint(state))
        if cut:
            # Drop the corresponding durable app-server turns as well as local memory.
            try:
                await self.app.call('thread/revert',{'threadId':self.thread_id,'beforeTurnId':cut['model_turn']})
                print('Rewound campaign thread at game turn',state['turn'],flush=True)
            except RuntimeError:
                # Some storage backends do not support in-place revert. Resume with only safe local context.
                print('In-place rewind unavailable; rebuilding from safe checkpoints.',flush=True)
                replacement=await self.app.thread()
                with db:
                    db.execute('UPDATE campaigns SET thread=? WHERE campaign=?',(replacement,name))
                self.thread_id=replacement
            self.j.trim(name,cut['n'])

    async def decision(self,state,status):
        await self.prepare(state,status)
        req=status.get('request')
        shown=None
        if req and req.get('list'):
            row=self.j.db.execute('SELECT displayed FROM events WHERE campaign=? AND n=?',(state['campaign'],req['list'])).fetchone()
            if not row or not row[0]: raise ValueError('Displayed list is unavailable')
            shown=json.loads(row[0])
        v=self.j.view(state)
        self.app.packet(v,state['choices'],shown or [])
        prompt=RUBRIC
        if req:
            prompt="""Answer the player using the tools. Numbered references ALWAYS identify rows in shown_list,
even if state has changed. Distinguish previous recommendations from what is legal now. Set goal only
when the player expresses a preference; otherwise preserve campaign_view.goal. Return the updated
priorities and a concise answer. If asked about a city's builds, enumerate the actual legal choices
and explain the best choice there. Player message: """+req['text']
        else:
            prompt+=' Read current campaign_view and legal_choices before ranking.'
        event=None
        def started(turn):
            nonlocal event
            event=self.j.begin(state,status['token'],fingerprint(state),turn)
        for attempt in range(2):
            raw=await self.app.turn(self.thread_id,prompt,CHAT if req else RANK,started)
            try:
                result=json.loads(raw)
                if req:
                    if not all(isinstance(result[k],str) for k in ('goal','answer','priorities')) or not result['answer'].strip():
                        raise ValueError('Incomplete chat reply')
                else:
                    result=validate(result,state['choices'])
                return event,result
            except (KeyError,ValueError,TypeError) as exc:
                if attempt: raise
                prompt+=' Previous response failed validation: '+str(exc)+'. Read legal_choices and correct it.'

async def loop(app,j):
    advisor=Advisor(app,j)
    last_message=''
    while True:
        panel=Panel()
        running=None
        used=None
        retry_at=0
        try:
            await asyncio.wait_for(panel.connect(),7)
            current=None
            state=None
            last_focus=None
            settings_key=None
            while True:
                s=await asyncio.wait_for(panel.status(),8)
                if not s:
                    message='Waiting for the installed advisor UI. Reload a single-player save.'
                    if message!=last_message: print(message,flush=True)
                    last_message=message
                    await asyncio.sleep(1)
                    continue
                if s.get('settingsVersion')==1:
                    change=s.get('change')
                    sync_key=(s['token'],change['id'] if change else 0)
                    if change or settings_key is None or settings_key[0]!=s['token']:
                        if await asyncio.wait_for(panel.settings(s,app.preferences),8):
                            settings_key=sync_key
                if s.get('focus')!=last_focus:
                    last_focus=s.get('focus')
                    if last_focus: print('Map focus:',last_focus,flush=True)
                if running and running.done():
                    try:
                        n,result=running.result()
                        if (s['token'],s['revision'])==used[:2] and not s['dirty']:
                            ok=await asyncio.wait_for(panel.deliver(asked,n,result,bool(asked.get('request'))),8)
                            if ok:
                                advisor.j.commit(n,result,bool(asked.get('request')))
                                print(f"Turn {state['turn']} · {'chat' if asked.get('request') else 'ranking'} displayed",flush=True)
                                if asked.get('request'): used=None
                            else: used=None
                        else: used=None
                    except (ValueError,TypeError,KeyError,RuntimeError,TimeoutError,ConnectionError) as exc:
                        print('Advisor request failed:',str(exc)[:400],flush=True)
                        await asyncio.wait_for(panel.notice(s,'Request failed. Retrying in 10 seconds…'),5)
                        retry_at=asyncio.get_running_loop().time()+10
                        used=None
                    running=None
                    continue
                key=(s['token'],s['revision'])
                req=s.get('request')
                target=(*key,req['id'] if req else 0)
                if not running and s['bytes'] and not s['dirty'] and used!=target and asyncio.get_running_loop().time()>=retry_at:
                    if key!=current:
                        state=await asyncio.wait_for(panel.snapshot(s),60)
                        if state is not None: current=key
                    if state and current==key:
                        if req and req['text'].strip().lower()=='/ping':
                            await asyncio.wait_for(panel.deliver(s,0,{'answer':f"Connected. Civ VI reports turn {state['turn']}."},True),8)
                            continue
                        if req or not s['shown'] or used is None:
                            used=target
                            asked=s
                            running=asyncio.create_task(advisor.decision(state,s))
                        else:
                            used=target
                await asyncio.sleep(.45)
        except (OSError,ValueError,asyncio.IncompleteReadError,TimeoutError) as exc:
            message=f'Waiting for game bridge: {str(exc)[:250]}'
            if message!=last_message: print(message,flush=True)
            last_message=message
        finally:
            if running:
                running.cancel()
                with contextlib.suppress(asyncio.CancelledError,Exception): await running
            with contextlib.suppress(OSError): await panel.close()
        await asyncio.sleep(2)

async def main():
    DATA.mkdir(parents=True,exist_ok=True,mode=0o700)
    stop_file=DATA/'stop.request'
    with (DATA/'running.lock').open('a') as lock:
        try: fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        except BlockingIOError:
            if sys.argv[1:]==['stop']:
                stop_file.touch()
                print('Stopping the running advisor.')
                return
            raise SystemExit('The advisor is already running.')
        if sys.argv[1:]==['stop']:
            print('The advisor is stopped.')
            return
        stop_file.unlink(missing_ok=True)
        with tempfile.TemporaryDirectory(prefix='turn-advisor-') as tmp:
            app=Runtime(Path(tmp))
            journal=Journal(DATA/'campaigns.sqlite')
            try:
                await app.start()
                app.preferences=await Preferences.discover(app,DATA/'preferences.json')
                runner=asyncio.create_task(loop(app,journal))
                try:
                    while not stop_file.exists() and not runner.done():
                        await asyncio.sleep(.7)
                    if runner.done(): await runner
                finally:
                    runner.cancel()
                    with contextlib.suppress(asyncio.CancelledError): await runner
            finally:
                journal.db.close()
                await app.close()

if __name__=='__main__':
    try: asyncio.run(main())
    except KeyboardInterrupt: pass
