# Working on Civ VI Turn Advisor

Read [How Civ VI Turn Advisor works](docs/architecture.md) for the request lifecycle, storage model and component boundaries.

## Project map

- `mod/AdvisorState.lua` reads player-visible state and enumerates legal candidates. `mod/TurnAdvisor.lua` and its XML render cards, manage the chat draft and submit the order selected by the player.
- `bridge.py` handles local FireTuner frames. `companion.py` coordinates snapshots, revisions, UI delivery and retries. `mcp_game.py` exposes the read-only snapshot to the model.
- `runtime.py` manages Codex app-server over stdio. `decisions.py` validates responses and maintains campaign checkpoints. `preferences.py` owns model overrides and window geometry.
- `setup.py` installs the mod. `autostart.py` installs the per-user launcher built from `macos/SteamWatcher.swift`. Edit the tracked sources before running either installer.

## Behavior to preserve

Keep each game order behind a deliberate click on a current recommendation. Recheck legality, target identity and revision at submission. A map preview may select a unit and move the camera. Keep model tools read-only and restrict their data to what the player can see or previously observed.

Resolve chat references against the list displayed when the question was sent. Keep requests tied to campaign and game revision, and respect save rewinds when resuming a model thread. Preserve existing preferences and journal data when changing storage formats.

## Verification

Run these from the repository root with Python 3.11+ and Lua 5.3. The first two commands use fixtures and run without Civ VI or Codex sign-in.

```sh
python3 -B -m unittest discover -s tests -v
lua5.3 tests/panel.lua
```

Use `lua` if that is the executable name for Lua 5.3. On a Mac with a graphical login and Xcode Command Line Tools, also run:

```sh
python3 -B tests/macos_lifecycle.py
```

The lifecycle test compiles the watcher and runs a disposable app and companion. For changes to engine calls or HUD geometry, verify in a disposable fullscreen campaign and report the live result separately from the fixture tests. Keep personal saves, journals, credentials and local binaries outside Git.

Group each behavior change with its regression tests in a focused commit. GitHub Actions runs the suites and checks installation from the release ZIP. A pushed version tag publishes the tested ZIP to GitHub Releases.
