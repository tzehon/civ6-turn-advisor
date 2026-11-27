import asyncio
import json
import unittest
from types import SimpleNamespace
from unittest.mock import Mock

from runtime import Runtime


class RuntimeTests(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        self.app = Runtime('.')
        self.stdout = asyncio.StreamReader()
        self.app.process = SimpleNamespace(stdout=self.stdout, stdin=Mock())

    def notify(self, method, params):
        message = {'method': method, 'params': params}
        self.stdout.feed_data(json.dumps(message).encode() + b'\n')

    async def test_buffered_completion_survives_disconnect(self):
        self.notify('turn/completed', {'turn': {'id': 'a', 'status': 'completed'}})
        self.stdout.feed_eof()
        await self.app._reader()
        event = await self.app.next_notification('a')
        self.assertEqual(event['turn']['status'], 'completed')
        with self.assertRaises(ConnectionError):
            await asyncio.wait_for(self.app.next_notification('login'), 1)
        with self.assertRaises(ConnectionError):
            await self.app.call('account/read', {})

    async def test_disconnect_wakes_inflight_requests_and_listeners(self):
        request = asyncio.create_task(self.app.call('account/read', {}))
        listener = asyncio.create_task(self.app.next_notification('a'))
        await asyncio.sleep(0)
        self.stdout.feed_eof()
        await self.app._reader()
        for task in (request, listener):
            with self.assertRaises(ConnectionError):
                await asyncio.wait_for(task, 1)
        self.assertFalse(self.app.pending)

    async def test_failed_write_releases_request(self):
        self.app.process.stdin.write.side_effect = BrokenPipeError()
        with self.assertRaises(BrokenPipeError):
            await self.app.call('account/read', {})
        self.assertFalse(self.app.pending)
