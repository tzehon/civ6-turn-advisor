# How Civ VI Turn Advisor works

The Lua mod asks Civ which moves are legal. A Python companion gives those choices to Codex and sends the ranking back to the panel. The player decides which order to issue.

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

The companion polls FireTuner on `127.0.0.1:4318`. It reads the mod’s snapshot in chunks and writes a temporary JSON file for each decision. Codex app-server talks to the companion over stdio. Its MCP server reads three fields from that file.

| Tool | What Codex can read |
| --- | --- |
| `campaign_view` | Visible game state, past sightings, victory goal, and recent decisions |
| `legal_choices` | Actions Civ allows, their IDs, and the facts behind them |
| `shown_list` | The ranking attached to the player’s chat question |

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

To offer **Research Mining**, Lua checks `CanResearch` and records the technology ID, hash, and boost status. Game events trigger a fresh snapshot after about 0.45 seconds of quiet. A five-second check catches missed events.

The 100-point rubric gives 30 points each to urgency and strategy, and 20 each to opportunity cost and the cost of waiting. Python checks the IDs, scores, explanations, and top-two comparison. If a check fails, Codex gets one retry. Lua drops a late ranking if the position has changed.

Clicking **Research Mining** checks the position again. Lua finds Mining in the current choices and passes its hash to `UI.RequestPlayerOperation`. The action buttons lock while the order is pending.

## What runs where

| Code | What it does |
| --- | --- |
| [State reader](../mod/AdvisorState.lua) | `AdvisorCapture` reads visible facts and builds legal choices. Add new choices here. |
| [Panel](../mod/TurnAdvisor.lua) · [XML layout](../mod/TurnAdvisor.xml) · [Manifest](../mod/TurnAdvisor.modinfo) | The manifest loads the panel. XML defines controls. Lua handles chat, cards, and map pins. For a card click, follow `clickAction` to `submit`. |
| [FireTuner connection](../bridge.py) · [Companion](../companion.py) | The bridge reads and writes frames. The companion polls the panel, starts decisions, and delivers replies. |
| [Codex runtime](../runtime.py) · [MCP tools](../mcp_game.py) | The runtime handles sign-in, threads, and streamed responses. The tools serve the current decision’s JSON file. |
| [Decisions](../decisions.py) · [Preferences](../preferences.py) | `RUBRIC` guides ranking. `validate` checks results. `Journal` stores campaign history. Preferences store model choices and panel size and position. |
| [Mod installer](../setup.py) · [Autostart installer](../autostart.py) · [Watcher](../macos/SteamWatcher.swift) · [Launcher](../advisor) | The installer bundles Lua for Civ. The Swift watcher starts the companion when Steam launches Civ and checks a lock to avoid starting it twice. |

## Why chat still knows what “#2” meant

A turn can have several rankings. When you send a question, the panel includes the displayed list ID. The companion retrieves that list from SQLite for `shown_list`, so “#2” still refers to the same move after a refresh. A load token identifies the panel session, and a revision identifies the position within it.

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

The companion keeps `campaigns.sqlite` and `preferences.json` in `~/Library/Application Support/Civ6 Turn Advisor/`. It identifies a campaign by its game and map seeds, player, civilization, and ruleset. Two games with identical values can share a history.

Loading turn 20 after reaching turn 23 discards advisor history from turn 20 onward. Even a turn-20 reload drops turn-20 chat and sightings because the save does not identify which actions came before it. If app-server cannot rewind the thread, the companion starts a new one using the retained history.

## Tests and references

The Python suite uses an [Ottawa snapshot](../tests/ottawa.json) for ranking and rollback. The [Lua harness](../tests/panel.lua) exercises panel callbacks and card clicks. The [macOS lifecycle test](../tests/macos_lifecycle.py) launches a disposable app to check the watcher. [Test commands](../AGENTS.md)

The FireTuner adapter was written independently. The reference project at commit `75d7ec33b301072a56530ab163417ce701b9f698` had no declared license. [Civ6MCP reference](https://github.com/JonesDevlin/Civ6MCP) · [App-server protocol](https://developers.openai.com/codex/app-server)
