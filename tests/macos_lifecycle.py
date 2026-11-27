"""Exercise the current watcher with a disposable macOS app and an isolated companion."""
import os
from pathlib import Path
import plistlib
import signal
import subprocess
import sys
import tempfile
import time
import uuid

WATCHER_SOURCE = Path(__file__).resolve().parents[1] / 'macos/SteamWatcher.swift'


def wait_for(condition, description):
    deadline = time.monotonic() + 20
    while not condition():
        if time.monotonic() >= deadline:
            raise AssertionError(description)
        time.sleep(.1)


def run(root):
    bundle = 'local.turn-advisor.fixture-' + uuid.uuid4().hex
    app = root / 'Fixture.app/Contents'
    executable = app / 'MacOS/Fixture'
    executable.parent.mkdir(parents=True)
    (app / 'Info.plist').write_bytes(plistlib.dumps({
        'CFBundleIdentifier': bundle, 'CFBundleName': 'Lifecycle Fixture',
        'CFBundleExecutable': 'Fixture', 'CFBundlePackageType': 'APPL', 'LSUIElement': True}))
    source = root / 'fixture.swift'
    source.write_text('import AppKit\nlet app = NSApplication.shared\napp.setActivationPolicy(.accessory)\napp.run()\n')
    subprocess.run(['xcrun','swiftc',str(source),'-o',str(executable)],check=True)
    counts = root / 'events'
    counts.touch()
    companion = root / 'advisor'
    companion.write_text(f'#!{sys.executable}\n' + """
import fcntl, os, time
from pathlib import Path
here = Path(__file__).parent
with (here/'running.lock').open('a') as lock:
    fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    stop = here/'stop.request'
    stop.unlink(missing_ok=True)
    with (here/'events').open('a') as stream: print('start', os.getpid(), file=stream)
    try:
        while not stop.exists(): time.sleep(.05)
    except KeyboardInterrupt:
        pass
    with (here/'events').open('a') as stream: print('stop', os.getpid(), file=stream)
""")
    companion.chmod(0o700)
    events = lambda: counts.read_text().splitlines()
    watcher_binary = root / 'SteamWatcher'
    subprocess.run(['xcrun', 'swiftc', '-O', str(WATCHER_SOURCE), '-o', str(watcher_binary)], check=True)
    watcher = subprocess.Popen([str(watcher_binary), bundle, str(companion), str(root)], start_new_session=True)
    children = []
    try:
        for cycle in range(2):
            game = subprocess.Popen([str(executable)])
            children.append(game)
            start_count = cycle * 2 + 1
            wait_for(lambda: len(events()) >= start_count, 'Companion did not start')
            # Exercise a complete reconciliation timer with the app still running.
            time.sleep(6.3)
            assert len(events()) == start_count and events()[-1].startswith('start ')
            game.terminate()
            game.wait(timeout=8)
            wait_for(lambda: len(events()) == start_count + 1, 'Companion did not exit')
            assert events()[-1] == events()[-2].replace('start ', 'stop ', 1)
            print(f'Cycle {cycle+1}: one companion started, stayed active, and stopped on quit.',flush=True)

        manual = subprocess.Popen([str(companion)])
        children.append(manual)
        wait_for(lambda: len(events()) == 5, 'Manual fixture did not start')
        game = subprocess.Popen([str(executable)])
        children.append(game)
        time.sleep(7)
        assert manual.poll() is None and len(events()) == 5
        game.terminate()
        game.wait(timeout=8)
        manual.wait(timeout=16)
        assert events()[-1] == 'stop ' + str(manual.pid)
        print('An existing companion was adopted and stopped without starting a duplicate.')
    finally:
        os.killpg(watcher.pid, signal.SIGTERM)
        watcher.wait(timeout=6)
        for child in children:
            if child.poll() is None: child.terminate()
            child.wait(timeout=6)


if __name__ == '__main__':
    with tempfile.TemporaryDirectory(prefix='advisor-watcher-test-') as tmp:
        run(Path(tmp))
