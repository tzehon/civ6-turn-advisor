# Civ VI Turn Advisor for macOS

Get up to five ranked moves each turn in fullscreen Civilization VI. Each card shows what to do, why it matters this turn, and what you give up. Click a card’s action button to issue the order, or play through Civ’s usual controls. The advice updates after you move.

[Architecture and diagrams](https://github.com/tzehon/civ6-turn-advisor/blob/main/docs/architecture.md)

## Install

You need the Steam version of Civ VI on macOS, Python 3.11+, and the Codex CLI on your path. The advisor uses your ChatGPT sign-in and plan limits. It opens a browser if you need to sign in. Automatic launch also requires Xcode Command Line Tools.

1. Quit Civ VI. In `~/Library/Application Support/Sid Meier's Civilization VI/Firaxis Games/Sid Meier's Civilization VI/AppOptions.txt`, set `EnableTuner 1`. **Enabling FireTuner disables Civ VI achievements.** Use a disposable save if achievements matter to you.
2. Keep the checkout or extracted release ZIP where you want to run it. From that folder, install the mod and its automatic launcher.

   ```zsh
   python3 -B setup.py install
   python3 -B autostart.py install
   ```

3. Open Civ VI from Steam. Enable **Turn Advisor** under **Additional Content → Mods**, then load a single-player game. The launcher starts the companion with Civ and stops it when you quit. For manual launch, skip the autostart command and run `./advisor` while playing.

## Play

- **Moves** ranks actions across your empire. Expand a card to see its score, reason, and trade-off. **Research Mining** starts Mining. **Keep** leaves the current choice in place for this turn. **End turn** appears when Civ reports you can finish.
- **Map** marks the target hex and selects the unit for a unit move. The panel stays open. **Clear pins** removes the markers.
- **Advisor chat** accepts questions and goals such as “Can Ottawa keep building the Settler?” or “I want a science victory.” **Why #1 over #2?** uses the list you were looking at. You can keep typing while rankings refresh.
- Set **Model**, **Reasoning**, and **Speed** below the title. Your choices take effect on the next request and carry over to other campaigns. Reasoning starts at **Low**. Pick **Default** to use your Codex setting. If a model lacks your chosen effort or speed, switching back to a compatible model restores it.
- Drag the title to move the panel, either gold side grip to change its width, or the lower-right corner to resize both dimensions. When collapsed, drag **≡ Advisor** and click **Open** to expand. Releasing the mouse saves the position and size.

### Which moves are covered?

The advisor can suggest where to settle, what to build or research, which civics to pursue, and where to place districts and wonders. It also checks builder improvements and some diplomatic actions. For unit moves, it checks visible, vacant hexes the unit can reach in your territory or neutral territory. It accounts for loyalty and diplomatic favor when the ruleset supports them. Combat, foreign-territory movement, purchases, repairs, corps and armies, negotiated deals, and World Congress votes have limited or no coverage.

In the fullscreen Ottawa test, the advisor matched the production menu, refreshed after a Warrior moved, and answered a question about the displayed list. Reloading the opening autosave restored the starting Settler and Warrior in the advisor’s view. Duplicate-unit selection has a Lua test. Specialist expansion actions still need live testing.

## Troubleshooting

- **Panel missing?** Check that the mod is enabled and reload the save. Restart Civ after a mod update if the old panel persists.
- **Panel open but silent?** Close other FireTuner clients. Send `/ping` in advisor chat. A reply with the current turn confirms the panel and companion can talk. Check `~/Library/Application Support/Civ6 Turn Advisor/watcher.log` for launcher errors.
- **Testing the model connection?** Run `python3 -B model_probe.py --sample` for a signed-in request using sample data. For a live probe, disable automatic launch with `python3 -B autostart.py remove` and stop the companion with `./advisor stop`. Run `python3 -B probe.py` for a turn-number reply or `python3 -B model_probe.py` for a model reply. Stop the probe before restarting the companion.

## Uninstall

Quit Civ VI and run these commands from the project folder.

```zsh
python3 -B autostart.py remove
./advisor stop
python3 -B setup.py uninstall
```

Set `EnableTuner 0` in `AppOptions.txt` before relaunching if you want to turn FireTuner off. The uninstall keeps your saves and local advisor history.
