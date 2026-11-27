# Civ VI Turn Advisor for macOS

A native Civ VI HUD panel ranks legal actions in your single-player game. Click the action on any ranked card to issue that order inside Civ VI. The model supplies rankings and explanations. Only your click submits an order.

For a walkthrough of a recommendation, the process diagram, and a guide to the source files, see [How Civ VI Turn Advisor works](https://github.com/tzehon/civ6-turn-advisor/blob/main/docs/architecture.md).

## Play

Launch Civilization VI from Steam as usual. With automatic launch enabled, a small macOS login helper starts the companion when Civ opens and stops it when you quit the game. It also recognizes a Civ session that is already running. You can leave Terminal closed.

Enable **Turn Advisor** under **Additional Content → Mods**, then start or load a single-player campaign. Fullscreen works. The advisor sits to the left of the production menu. In **Moves**, the first card opens with its explanation, trade-off and comparison. Click another card for its reasoning. Each card has an action button, including **Found city**, **Move Warrior**, **Research Pottery**, and **End turn** when eligible. **Map** previews the exact unit and target hex. The card rechecks the current position before submitting and blocks duplicate clicks while Civ updates. **Keep** acknowledges the current build or research choice for this turn. The panel stays open on your expanded card. The camera places the marked tile beside it. **Clear pins** removes the markers. Duplicate names get numbered within the current roster, and each unit card describes its position relative to a city or terrain. The header close button collapses the panel. **Open** reopens it.

**Why #1 over #2?** asks about the list on screen. In **Advisor chat**, type a question and press Return or **Send**. Try “What can Ottawa build right now?” or “I want a science victory.” A list reference follows the displayed list into chat. New rankings preserve your draft. Type `/ping` to test both directions with the authoritative game turn.

A new turn and changes during a turn trigger fresh advice. The game combines event bursts and periodically checks for missed events. While the model is working, Civ remains playable. Rankings with obsolete IDs or superseded game revisions are rejected. The score is comparative, with urgency and strategic contribution weighted 30 each, and opportunity cost and cost of waiting weighted 20 each.

## Model controls and window layout

The **Model**, **Reasoning**, and **Speed** buttons sit directly beneath the advisor title in both Moves and chat. Click the current value to open its picker. The checked option is selected. **Default** shows the effective Codex setting for the chosen model. The advisor starts with its previous Low reasoning override. Pick **Default** in Reasoning if you prefer your Codex configuration.

Choices apply to the next model request and are shared across campaigns. The companion saves them in `~/Library/Application Support/Civ6 Turn Advisor/preferences.json`, along with window placement. An explicit selection persists through restarts. When a different model lacks your selected effort or speed, its picker shows the available default and identifies the unavailable preference. Switching back restores your selection.

Drag the title banner to move the open panel. Drag the gold grip halfway down either side to change its width, or drag the lower-right corner to change width and height together. When collapsed, drag the **≡ Advisor** area to move the bar and click **Open** to expand it. Position and size are saved when you release the mouse.

## One-time setup and reconnect

Use a checkout or extract the macOS ZIP attached to a tagged GitHub Release. Keep that folder in a stable location because the automatic launcher uses its path.

This Mac has the Steam/Aspyr build, both expansion bundles, Python 3.15 and Codex CLI 0.172.0. The companion requires Python 3.11+ and `codex` on PATH. It uses Python’s standard library. To install or update the mod from the project directory:

```zsh
python3 -B setup.py install
python3 -B autostart.py install
```

Automatic launch is a one-time, per-user setup and persists across Mac restarts. The installer uses Apple’s Swift compiler from the Command Line Tools. To disable automatic launch, run `python3 -B autostart.py remove` in the project directory. For a manual session, run `./advisor`.

The mod destination is `~/Library/Application Support/Sid Meier's Civilization VI/Sid Meier's Civilization VI/Mods/TurnAdvisor`. The installer bundles the Lua state reader into the panel entry point so cached mod manifests can load it.

**FireTuner disables achievements in Civilization VI.** It is enabled on this Mac for this advisor. The game’s own English setting is labeled “Tuner (disables achievements).” Its file is `~/Library/Application Support/Sid Meier's Civilization VI/Firaxis Games/Sid Meier's Civilization VI/AppOptions.txt`. Use a separate campaign when achievement eligibility matters. Existing-save eligibility after using the tuner has not been verified.

App-server starts over stdio. It uses the personal ChatGPT session reported by `account/read`. If sign-in is needed it opens the browser URL from `account/login/start` with type `chatgpt`, waits for completion and checks the account again. Model requests use the ChatGPT plan and its usage limits. No API key setup is required.

The companion reconnects to FireTuner when a campaign loads. Close other tuner clients while using it. With automatic launch enabled, the helper retries if the companion exits while Civ is running. If the panel is missing, confirm the mod is enabled and reload the save. After a mod update, a full Civ restart also refreshes the mod manifest. Automatic launch writes diagnostics to `~/Library/Application Support/Civ6 Turn Advisor/watcher.log`. A manual foreground run also reports completed tool calls and panel deliveries. For transport diagnostics, temporarily disable automatic launch before stopping a foreground companion with Control-C or running `./advisor stop`.

## Decision coverage

- **Opening and movement.** A Settler may found its current tile when the engine allows it. The advisor can compare that with moving to specific visible, reachable tiles. Site facts include water, terrain, visible resources, yields and adjoining unexplored hexes. Destination checks use remaining movement and the engine’s reachability and operation tests. Movement candidates currently cover vacant visible tiles in your territory or neutral territory. Military attack planning and foreign-territory pathing are outside current coverage.
- **Production and districts.** The reader examines each owned city and its current queue. It checks ordinary units, buildings, projects, and placement targets for districts and wonders. The current queue can appear as a “Continue” choice. Purchases, corps/army variants and repair-specific menu entries have limited coverage.
- **Research, civics and builders.** The live player’s technology and civic availability, boosts, current selections, unit charges and legal improvement targets constrain suggestions.
- **Diplomacy and expansions.** The reader uses met rivals, visible units, current war status, diplomatic-action availability, city loyalty and diplomatic favor where available. It supplies civilization abilities, ruleset, speed and difficulty. Specialist expansion screens, World Congress voting and negotiated deals have limited coverage.
- **End Turn.** Offered when the engine reports no turn blocker, ready unit or pending city strike. Click **End turn** to submit Civ’s standard end-turn request.

Campaign state lives in `~/Library/Application Support/Civ6 Turn Advisor/campaigns.sqlite`. The journal includes observations, the active thread ID, displayed lists and strategy. A campaign key combines game and map seeds, local player, civilization and ruleset. Recreating a game with all of those values identical can collide. Sightings are turn-stamped and filtered by plot and unit visibility. The model receives a separate last-known list. Loading an earlier turn removes later local checkpoints and rewinds the model history. A fresh load of the same turn conservatively drops ambiguous same-turn chat and observations. If in-place rewind is unavailable, the companion rebuilds the active conversation from retained safe checkpoints.

## Live verification on this Mac

The fullscreen deterministic reply and the signed-in ChatGPT reply both reached the native panel on turn 1. In Ottawa, the captured legal set matched the production menu: Monument, Builder, Scout, Warrior and Slinger. Settler was unavailable at population one. Five ranked suggestions appeared, and the panel accepted a new list after the Warrior moved within turn 1. The chat comparison queried the exact displayed list.

Reloading the turn-one autosave restored the two unmoved starting units and removed Ottawa from the advisor’s view. The same campaign thread resumed. The panel ranked founding on the current fresh-water coastal tile first and also offered a specific Warrior move, research and an alternative Settler move. An independent two-turn app-server test verified that reverting in place retained exactly the earlier turn. Specialist expansion actions and a campaign with duplicate Warriors have not been play-tested. The duplicate-unit selection case is covered by the Lua UI harness.

## Verification and diagnostics

```zsh
python3 -B -m unittest discover -s tests -v
```

With Lua 5.3 available, also run `lua tests/panel.lua`. The suite exercises the sample Ottawa snapshot, recommendation counts, duplicate and unavailable IDs, scores, exact-list chat, stale answers, map focus, collapsing cards, draft preservation, rollback and the three read-only MCP tools.

The macOS lifecycle suite builds the Swift watcher from this checkout and tests startup, shutdown, and adoption of an existing companion. Run it in a graphical macOS session with Xcode Command Line Tools.

```zsh
python3 -B tests/macos_lifecycle.py
```

GitHub Actions runs the Python, Lua and macOS suites on pushes and pull requests. A passing run packages the macOS distribution and checks installation and removal in a temporary home. Pushing a version tag such as `v1.0.0` publishes that ZIP to GitHub Releases after the checks pass.

`python3 -B model_probe.py --sample` separately tests a signed-in model round trip over MCP with synthetic turn 37. For a live transport-only diagnostic, stop the regular companion, run `python3 -B probe.py`, and send a message in **Advisor chat**. `python3 -B model_probe.py` tests the same UI path with the model. Restart `./advisor` for normal rankings.

The companion implements the local Nexus frame protocol independently. The reference repository at commit `75d7ec33b301072a56530ab163417ce701b9f698` had no repository license file or package license declaration. No source from it was incorporated. The model’s stdio MCP server only serves the immutable decision packet for its turn. It exposes `campaign_view`, `legal_choices`, and `shown_list`. Gameplay commands originate in the clicked native card. The private UI transport accepts data for presentation, with byte-escaped strings and validated IDs. [FireTuner reference](https://github.com/JonesDevlin/Civ6MCP) · [App-server protocol](https://developers.openai.com/codex/app-server)

## Uninstall

Stop the companion and quit Civ VI. From the project folder, run:

```zsh
python3 -B autostart.py remove
python3 -B setup.py uninstall
```

To restore the original Civ VI option, change `EnableTuner 1` back to `EnableTuner 0` in the AppOptions file above while the game is closed, then relaunch. Uninstalling the mod preserves your saves, project and local campaign history.
