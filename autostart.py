"""Install or remove the per-user macOS Civ VI lifecycle watcher."""
import argparse
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parent
DATA = Path.home() / 'Library/Application Support/Civ6 Turn Advisor'
LABEL = 'local.civ6-turn-advisor.watcher'
PLIST = Path.home() / 'Library/LaunchAgents' / (LABEL + '.plist')
WATCHER = DATA / 'SteamWatcher'
DOMAIN = f'gui/{os.getuid()}'
SERVICE = f'{DOMAIN}/{LABEL}'


def loaded():
    return subprocess.run(['/bin/launchctl', 'print', SERVICE],
                          stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0


def remove():
    if loaded():
        subprocess.run(['/bin/launchctl', 'bootout', SERVICE], check=True)
    PLIST.unlink(missing_ok=True)
    WATCHER.unlink(missing_ok=True)


def install():
    executables = [shutil.which(tool) for tool in ('python3', 'codex')]
    if not all(executables):
        raise SystemExit('Install Python 3.11+ and Codex before enabling automatic launch.')
    path = ':'.join(dict.fromkeys([str(Path(p).parent) for p in executables] +
                                  ['/opt/homebrew/bin', '/usr/local/bin', '/usr/bin', '/bin', '/usr/sbin', '/sbin']))
    DATA.mkdir(mode=0o700, parents=True, exist_ok=True)
    PLIST.parent.mkdir(parents=True, exist_ok=True)
    job = {'Label': LABEL, 'ProgramArguments': [str(WATCHER), 'com.aspyr.civ6.steam',
                                                str(ROOT / 'advisor'), str(DATA)],
           'RunAtLoad': True, 'KeepAlive': True, 'LimitLoadToSessionType': 'Aqua',
           'EnvironmentVariables': {'PATH': path}, 'ProcessType': 'Background',
           'StandardErrorPath': str(DATA / 'watcher.log')}
    with tempfile.TemporaryDirectory(dir=DATA) as tmp:
        binary = Path(tmp) / 'SteamWatcher'
        subprocess.run(['/usr/bin/xcrun', 'swiftc', '-O', str(ROOT / 'macos/SteamWatcher.swift'),
                        '-o', str(binary)], check=True)
        if loaded():
            subprocess.run(['/bin/launchctl', 'bootout', SERVICE], check=True)
        binary.replace(WATCHER)
    with tempfile.NamedTemporaryFile(dir=PLIST.parent, delete=False) as file:
        plistlib.dump(job, file)
    Path(file.name).replace(PLIST)
    subprocess.run(['/bin/launchctl', 'enable', SERVICE], check=True)
    subprocess.run(['/bin/launchctl', 'bootstrap', DOMAIN, str(PLIST)], check=True)
    print('Automatic companion launch is enabled for the Steam version of Civ VI.')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=['install', 'remove'])
    if parser.parse_args().action == 'install':
        install()
    else:
        remove()
