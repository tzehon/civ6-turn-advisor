"""Install or remove only this mod. Keep save data and campaign journals."""
from pathlib import Path
import argparse
import shutil
from xml.etree import ElementTree as ET
ROOT=Path(__file__).resolve().parent
DEST=Path.home()/"Library/Application Support/Sid Meier's Civilization VI/Sid Meier's Civilization VI/Mods/TurnAdvisor"

def main():
    p=argparse.ArgumentParser()
    p.add_argument('action',choices=['install','uninstall'])
    action=p.parse_args().action
    manifest=DEST/'TurnAdvisor.modinfo'
    if DEST.exists():
        if not manifest.is_file() or ET.parse(manifest).getroot().get('id')!='172abb50-b340-4c67-b2c5-11fdefb0a110':
            raise SystemExit('Folder already exists and does not identify this mod: '+str(DEST))
    if action=='install':
        DEST.mkdir(parents=True,exist_ok=True)
        for file in (ROOT/'mod').iterdir():
            if file.name=='TurnAdvisor.lua':
                # Civ caches the mod manifest until restart. Bundle our state reader into the entry point.
                body=file.read_text().replace('include("AdvisorState")',(ROOT/'mod/AdvisorState.lua').read_text(),1)
                target=DEST/file.name
                if not target.exists() or target.read_text()!=body: target.write_text(body)
            else:
                target=DEST/file.name
                if not target.exists() or target.read_bytes()!=file.read_bytes(): shutil.copy2(file,target)
        print('Installed Turn Advisor. Enable it in Additional Content, then load the campaign.')
    elif DEST.exists():
        for file in (ROOT/'mod').iterdir():
            (DEST/file.name).unlink(missing_ok=True)
        if not any(DEST.iterdir()): DEST.rmdir()
        print('Removed Turn Advisor mod files.')
if __name__=='__main__': main()
