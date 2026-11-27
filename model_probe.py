import asyncio
from pathlib import Path
import sys
import tempfile
from probe import serve
from runtime import Runtime

async def main():
    with tempfile.TemporaryDirectory(prefix='civ-advisor-probe-') as folder:
        app=Runtime(Path(folder))
        try:
            await app.start()
            thread=await app.thread(ephemeral=True)
            async def answer(turn,question):
                app.packet({'turn':turn},[],[])
                return await app.turn(thread,'Use the civ campaign_view tool for the turn number. Answer in one short sentence. Player question: '+question)
            if '--sample' in sys.argv:
                print(await answer(37,'Which turn is this sample?'))
            else:
                await serve(answer)
        finally:
            await app.close()

if __name__=='__main__':
    asyncio.run(main())
