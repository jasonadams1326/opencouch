<p align="center"><img src="docs/images/logo.png" alt="Open Couch" width="760"></p>

<p align="center"><b>Run your coding agents from a PS5 controller. Couch optional.</b><br>Hold R2, talk, let go. Free and open source. Runs locally, no telemetry.</p>

<p align="center"><a href="https://jasonadams1326.github.io/opencouch/"><img src="docs/images/demo.gif" alt="Demo: talking to an agent, then starting a new one with the controller" width="720"></a></p>

Open Couch is a small Mac menu bar app. It connects your controller to the agents running in [Ghostty](https://ghostty.org), with or without tmux.

## Contents

- [What it does](#what-it-does)
- [Install](#install)
- [Buttons](#buttons)
- [Browsers and games](#browsers-and-games)
- [Permissions and privacy](#permissions-and-privacy)
- [Working on it](#working-on-it)

## What it does

### Talk instead of typing

Hold R2 and speak into the controller's own microphone. Let go and the words land in your agent's prompt. Press ✕ to send, or turn on auto-send with R1.

<img src="docs/images/voice.png" alt="Holding R2 to talk. The light bar is red while it listens" width="560">

### Start another agent

Hold L2, aim a stick, let go. Claude or Codex opens in a new pane or tab, in the same folder. △ does the same for any of your repos.

<img src="docs/images/agent.png" alt="The L2 wheel, choosing a Claude or Codex pane or tab" width="560">

## Install

You need macOS 14 or later, a PS5 controller, Xcode or its command line tools, and Claude Code or Codex.

The easy way is to paste this into Claude Code or Codex:

```text
Install Open Couch on this Mac: https://github.com/jasonadams1326/opencouch
Clone it and follow the Install section of the README. Skip anything I already have.
Ask if I want voice before installing Wispr Flow and BlackHole.
Then walk me through the permissions and settings I have to click myself.
```

Or do it by hand:

**1. Get what it uses**

```sh
brew install opus
brew install --cask ghostty
brew install --cask wispr-flow blackhole-2ch   # only for voice
```

**2. Build and start it**

```sh
git clone https://github.com/jasonadams1326/opencouch
opencouch/scripts/install.sh
```

Allow it under Accessibility and Input Monitoring when macOS asks. It then starts by itself every time you log in.

**3. Set up voice.** In Wispr Flow, make Left Control the push-to-talk key and leave the microphone on Auto-detect. The controller's microphone works over Bluetooth, not USB.

**Your own commands.** Agents start as plain `claude` and `codex`, so they ask for permission as usual. To use your own aliases or flags, or to keep repos somewhere other than `~/code`, click the controller in the menu bar and choose Settings.

**Tab names.** A new tab is named after its folder, then the chat's name. Claude does that by itself. For Codex, add this to `~/.codex/config.toml`, under `[tui]`:

```toml
terminal_title = ["spinner", "thread-title"]
```

## Buttons

Options opens the main menu, which has this map too.

| Button | Action |
|---|---|
| R2 (hold) | Talk |
| Create | Start talking, press again to stop |
| ✕ / ○ | Send, yes / stop, no |
| □ | Clear the prompt |
| △ | New agent in any repo, in a new tab. □ switches Claude / Codex |
| L2 (hold) | New agent in this folder. Aim a stick and let go, or press ✕ Claude pane, △ Claude tab, □ Codex pane, ○ Codex tab |
| Left stick left/right | Next pane, tab or window, as one row |
| Left stick up/down, D-pad | Arrow keys |
| Left stick (press) | `/resume` an old conversation. Clears a half-written prompt |
| Right stick | Scroll |
| Right stick (press) | Close this pane or tab, after a yes / no |
| L1 | Zoom the pane |
| L1 (hold) + D-pad up/down | Larger / smaller text. In tmux, for the whole tab |
| R1 | Auto-send on or off |
| Touchpad | Agent mode (Shift+Tab) |
| PS | Go to another app's window; from there, back to Ghostty |
| Options | Main menu |

The light bar is red while it listens, green when auto-send is on and blue when it's off.

## Browsers and games

In a browser the controller is a mouse: left stick pointer, right stick scroll, ✕ click, □ right-click, ○ back, △ Enter, L1 / R1 tabs, R2 or Create to talk.

Click the touchpad to hand the controller to the page for a game, and again for the mouse. To have your games get it by themselves, list how their page titles start:

```sh
defaults write com.jasonadams.opencouch games -array "My Game" "Another Game"
```

If the PS button also opens Apple's Games app, turn that off:

```sh
defaults write com.apple.GameController bluetoothPrefsMenuLongPressAction -int 0
```

## Permissions and privacy

- **Accessibility** lets it press keys and move between windows. **Input Monitoring** lets it read the controller.
- No telemetry and no log files. It makes no network requests. Your voice goes to Wispr Flow, under their terms.
- It checks Wispr Flow's history only for whether a dictation has finished and how many words it had, never what you said.

## Working on it

- `swift test` runs the tests. `scripts/install.sh` rebuilds and restarts the app.
- It keeps no log. To see what it is doing, quit it and run `~/Applications/opencouch.app/Contents/MacOS/opencouch` in a terminal.
- The web page is in `site/`, with nothing to build.

[MIT license](LICENSE). Made by [Jason](https://github.com/jasonadams1326). Not affiliated with Sony, Anthropic or OpenAI.
