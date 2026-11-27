# Working on Turn Advisor

Use the [architecture guide](docs/architecture.md) to find the file that owns a behavior. Edit the tracked Lua and XML in `mod/`. The installer bundles the Lua files for Civ.

## Game and chat behavior

- Submit an order only when the player clicks its card. Check the game revision, target, and legality again at click time. **Map** may select a unit and move the camera.
- Give the model read-only tools. Keep current visibility and past sightings separate.
- Tie each reply to its campaign and revision. Resolve numbered references against the list displayed when the player asked. On reload, drop history from the discarded turns.
- Preserve saved preferences and campaign journals when changing their formats. Keep personal saves, credentials, journals, and binaries out of Git.

## Tests

From the repository root, run the Python and Lua suites with Python 3.11+ and Lua 5.3. They use fixtures and run offline.

```sh
python3 -B -m unittest discover -s tests -v
lua5.3 tests/panel.lua
```

Use `lua` if that is the name of your Lua 5.3 executable. For watcher changes, run the lifecycle test in a graphical macOS session with Xcode Command Line Tools.

```sh
python3 -B tests/macos_lifecycle.py
```

Check engine calls and panel layout in a disposable fullscreen save. Report what you saw in Civ separately from fixture results. Commit each behavior change with its regression tests. GitHub Actions runs the suites and checks the packaged installer. Pushing a version tag publishes the tested ZIP. [Workflow](.github/workflows/advisor.yml)
