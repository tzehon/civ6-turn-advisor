"""Private, fixed-operation FireTuner adapter. The MCP process never imports this module."""
import asyncio
import struct
import uuid


def lua_text(value):
    # Encode every UTF-8 byte as a three-digit decimal Lua string escape.
    return '"' + ''.join('\\%03d' % byte for byte in value.encode()) + '"'


class Bridge:
    def __init__(self):
        self.writer = None

    async def connect(self):
        self.reader, self.writer = await asyncio.wait_for(asyncio.open_connection('127.0.0.1', 4318), 3)
        await self.send(4, 'APP:TurnAdvisor')
        await self.send(4, 'LSQ:')
        while True:
            tag, frame = await self.frame()
            if tag == 4:
                fields = frame.rstrip(b'\0').split(b'\0')
                for i in range(0, len(fields)-1, 2):
                    if fields[i].isdigit() and fields[i+1] == b'InGame':
                        self.context = int(fields[i])
                        return
                if fields[0].isdigit():
                    raise ConnectionError('Waiting for an InGame context. Load a single-player campaign.')

    async def send(self, tag, message):
        data = message.encode() + b'\0'
        self.writer.write(struct.pack('<II',len(data),tag) + data)
        await self.writer.drain()

    async def frame(self):
        length, tag = struct.unpack('<II', await self.reader.readexactly(8))
        if length > 8_000_000:
            raise ConnectionError('Invalid FireTuner frame length')
        return tag, await self.reader.readexactly(length)

    async def _value(self, expression):
        marker = 'TA' + uuid.uuid4().hex
        # Serialize one command at a time. The adapter only constructs calls to the UI mailbox.
        stmt = 'local a=ExposedMembers.TurnAdvisor; local ok,v=pcall(function() return a and (' + expression + ') end); print("' + marker + '"..(ok and tostring(v or "") or ("!error "..tostring(v))))'
        await self.send(3, f'CMD:{self.context}:{stmt}')
        while True:
            tag, payload = await self.frame()
            if tag == 0xffffffff and marker.encode() in payload:
                result = payload.split(marker.encode(),1)[1].split(b'\0',1)[0].decode()
                if result.startswith('!error '):
                    raise ValueError(result)
                return result

    async def close(self):
        if self.writer:
            self.writer.close()
            await self.writer.wait_closed()
