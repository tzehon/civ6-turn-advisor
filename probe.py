"""Exercise the installed panel's chat mailbox without making any gameplay decision."""
import asyncio
import contextlib
from companion import Panel

async def serve(model=None):
    previous=None
    while True:
        panel=Panel()
        try:
            await asyncio.wait_for(panel.connect(),6)
            while True:
                status=await asyncio.wait_for(panel.status(),7)
                req=status and status.get('request')
                if req and not status['dirty']:
                    state=await panel.snapshot(status)
                    if state:
                        if model and req['text'].strip().lower()!='/ping':
                            reply=await model(state['turn'],req['text'])
                        else:
                            reply=f"Connected. Civ VI reports turn {state['turn']}."
                        accepted=await panel.deliver(status,0,{'answer':reply},True)
                        print(f"Turn {state['turn']}, chat {req['id']}, panel accepted={accepted}",flush=True)
                await asyncio.sleep(.5)
        except (OSError,ValueError,TimeoutError,asyncio.IncompleteReadError) as exc:
            if str(exc)!=previous: print('Waiting for game:',exc,flush=True)
            previous=str(exc)
        finally:
            with contextlib.suppress(OSError): await panel.close()
        await asyncio.sleep(2)
if __name__=='__main__': asyncio.run(serve())
