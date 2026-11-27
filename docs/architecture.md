# How Civ VI Turn Advisor works

Civ VI determines what you can do. The Lua mod reads the current position and builds a list of legal choices. A Python companion sends those choices and your campaign history to Codex for ranking. The mod displays the answer in fullscreen. Clicking **Research Mining**, for example, submits that specific order through Civ’s own UI API.

## How the components connect

```mermaid
flowchart TB
    accTitle: Advisor components and their connections
    accDescr: The Mac companion exchanges messages with the Civ panel and starts Codex. The model reads a snapshot through MCP. A player click in the panel submits an order to Civ.
    subgraph Game["Inside Civ VI"]
        Engine["Civ VI game state"]
        Panel["Native Lua and XML panel"]
        Engine -->|Visible facts and legal choices| Panel
        Panel -->|Order on player click| Engine
    end
    Watcher["macOS Steam watcher"] -->|Launches| Companion["Python companion"]
    Panel <-->|FireTuner on localhost| Companion
    Companion <-->|Campaign checkpoints and lists| Journal[("campaigns.sqlite")]
    Companion -->|Writes each decision| Packet["Temporary decision packet"]
    Companion <-->|JSON over stdio| Codex["Codex app-server"]
    Codex <-->|Tool calls and results| MCP["Read-only MCP server"]
    Packet -->|Snapshot data| MCP
```

## Follow one recommendation

```mermaid
sequenceDiagram
    participant UI as Civ VI Lua panel
    participant C as Mac companion
    participant A as Codex app-server
    participant M as Read-only MCP tools
    UI->>UI: Capture player-visible state and legal choices
    C->>UI: Poll status and read snapshot chunks over FireTuner
    C->>C: Write a decision packet with state and campaign history
    C->>A: Start a model turn over stdio
    A->>M: Request campaign view and legal choices
    M-->>A: Read from the current decision packet
    A-->>C: Return ranked IDs, scores and explanations
    C->>UI: Deliver validated recommendations for this revision
    UI->>UI: Recheck state and render cards
    opt Player clicks Research Mining
        UI->>UI: Look up the current candidate and submit the research order
    end
```

1. **Detect a change.** Starting a turn, moving a unit or changing city production marks the snapshot dirty. When the companion polls, the panel waits for about 0.45 seconds of quiet before recapturing a burst. A five-second fallback covers missed events. The revision advances only when the serialized snapshot changes.
2. **Build the choices.** For research, Lua asks the player’s technology manager which entries pass `CanResearch`. Each choice carries an ID such as `Technologies/<index>`, a localized title, a fact such as boost status, and the Civ technology hash needed to select it. Unit moves also carry the unit ID, starting hex and destination. Rival sightings are filtered using the local player’s visibility.
3. **Ask for a ranking.** The companion reads a complete snapshot, looks up the campaign thread and writes one temporary JSON packet. App-server runs one model turn at a time. Its MCP tools read that packet, so a follow-up tool call during the same decision sees the same position. The ranking prompt weights urgency and strategy at 30 points each, and opportunity cost and the cost of waiting at 20 each. The model assigns the comparative scores.
4. **Accept the result.** Python checks candidate membership, duplicate IDs, score range and order, explanations, and the top-two comparison. It asks for one correction if validation fails. Before displaying a list, Lua captures the position again. A changed revision invalidates the old answer, even when the game is still on the same turn.
5. **Apply the player’s choice.** Clicking **Research Mining** triggers another capture and looks up the ID in the current legal choices. Lua takes the hash from that candidate and calls `UI.RequestPlayerOperation` with `PlayerOperations.RESEARCH`. It locks the action buttons while the order is pending. A manual move through Civ’s ordinary controls triggers the same refresh. **Map** takes a separate path that focuses the unit or tile.

## What runs where

| Component | Responsibility and source |
| --- | --- |
| Native Civ mod | The manifest registers the in-game UI. XML defines the panel, cards, input controls and map markers. Lua binds controls to callbacks. Start with `AdvisorCapture` for facts, `ExposedMembers.TurnAdvisor` for messages, and `clickAction` and `submit` for orders. [Manifest](../mod/TurnAdvisor.modinfo) · [Layout](../mod/TurnAdvisor.xml) · [State reader](../mod/AdvisorState.lua) · [Panel](../mod/TurnAdvisor.lua) |
| Local game connection | The companion connects to FireTuner on loopback port 4318 and finds Civ’s `InGame` Lua context. `Panel.status` polls the mod’s mailbox. `Panel.snapshot` reads revision-tagged chunks. `Panel.deliver` returns a ranking or chat message. [FireTuner frames](../bridge.py) · [Panel adapter and polling loop](../companion.py) |
| Advisor runtime | `Runtime` launches `codex app-server` over stdio, checks ChatGPT sign-in, starts or resumes threads, and handles streamed notifications. Its separate MCP process exposes three argument-free reads. `campaign_view` holds facts and strategy, `legal_choices` holds candidate actions, and `shown_list` holds the ranking attached to a question. [Runtime](../runtime.py) · [MCP tools](../mcp_game.py) |
| Ranking and memory | `Advisor.decision` assembles the request and chooses the ranking or chat response schema. `validate` checks a ranking. `Journal` tracks the thread, checkpoints, player goal and displayed lists. [Decision orchestration](../companion.py) · [Schemas, rubric and journal](../decisions.py) |
| Model and window settings | The panel queues picker and geometry changes. The companion saves them and acknowledges the change ID. The model catalog supplies valid choices and defaults. The selected settings apply to the next model request and persist across campaigns. [Preferences](../preferences.py) |
| Installation and startup | The installer bundles the state reader into the Lua entry point. For automatic startup, a per-user launch agent runs a Swift watcher that observes the Steam game process. A file lock allows it to recognize an already-running companion. The shell launcher also supports manual startup. [Mod installer](../setup.py) · [Launch agent installer](../autostart.py) · [Watcher](../macos/SteamWatcher.swift) · [Launcher](../advisor) |

## Why chat still knows what “#2” meant

A single turn can have several rankings. The **campaign key** identifies the game, the **load token** identifies this instance of the panel, and the **revision** identifies a captured position within that load. A **displayed list ID** identifies the particular ranking the player saw. A chat request carries its list ID and its own request ID. The companion retrieves that list from the journal and supplies it through `shown_list`. This lets the model explain an earlier ranking and consult `legal_choices` for what is possible now.

The companion stores `campaigns.sqlite` and `preferences.json` under `~/Library/Application Support/Civ6 Turn Advisor/`. SQLite maps the campaign to its app-server thread and records a checkpoint when a model turn starts. The companion records a list as displayed after the panel accepts it. The decision packet is temporary. The model can read the game facts included in that packet through MCP, while gameplay orders originate in the panel’s click handler.

## What happens when you reload a save

```mermaid
flowchart TD
    accTitle: Campaign history after loading a save
    accDescr: A new campaign starts a thread. An existing campaign resumes its thread and checks for checkpoints on a discarded timeline. A rewind trims local history and reverts or replaces the thread.
    Load["Read the loaded campaign key and turn"] --> Known{"Stored thread for this campaign?"}
    Known -->|No| New["Start and store a campaign thread"]
    Known -->|Yes| Resume["Resume the stored thread"]
    Resume --> Cut{"Any checkpoints at or after the loaded turn?"}
    Cut -->|No| Ready["Build the next decision packet"]
    Cut -->|Yes| Revert["Revert to before the first affected model turn"]
    Revert -->|Succeeded| Trim["Trim local checkpoints from the cutoff onward"]
    Revert -->|Revert unavailable| Replace["Start and store a replacement thread"]
    Replace --> Trim
    Trim --> Ready
    New --> Ready
```

On loading an earlier save, the companion finds the first checkpoint at or after the loaded turn, reverts the model thread to before that checkpoint, and trims the local history. If in-place revert is unavailable, it starts a replacement thread with retained campaign context. Reloading the same turn also drops that turn’s ambiguous history. The campaign key combines the game and map seeds, local player, civilization and ruleset, so recreating a game with identical inputs can reuse the key. [Journal and cutoff logic](../decisions.py) · [Thread recovery](../companion.py)

## Where to make and verify a change

| If you want to change… | Start here | Verify with |
| --- | --- | --- |
| Which moves the advisor can suggest | Add the candidate and its evidence to the appropriate collector in the state reader. For an executable action, carry the engine arguments in the candidate and handle the click in the panel. | Exercise the click and stale-state cases in the [Lua panel harness](../tests/panel.lua). Compare the choice against Civ’s actual menu or map in a disposable save. |
| How existing choices are ranked or explained | Edit `RUBRIC`, the response schema or `validate`. Follow the chat path in `Advisor.decision` for numbered references. | Replay the [Ottawa fixture](../tests/ottawa.json) with the [advisor tests](../tests/test_advisor.py). These check contracts and history with a scripted model. |
| The HUD, pickers or companion startup | Change XML and panel callbacks for the HUD, preferences for persisted choices, or the Swift watcher for launch behavior. | Run the [panel harness](../tests/panel.lua), [preference tests](../tests/test_preferences.py), [runtime disconnect tests](../tests/test_runtime.py) or [macOS lifecycle suite](../tests/macos_lifecycle.py) for the component you changed. |

For a connection problem, start with `/ping` in advisor chat. The companion returns the captured turn directly. If that works, the fullscreen round trip is functioning. The sample model probe exercises ChatGPT sign-in and MCP separately. The repository guide includes the commands, supported decisions and live-game verification results. [Transport probe](../probe.py) · [Model probe](../model_probe.py) · [Player and setup guide](../README.md) · [Contributor checks](../AGENTS.md) · [CI and release workflow](../.github/workflows/advisor.yml)
