# VR TAS recordings and the freeze watchdog

## Using it

Launcher, VR tab:

- **Record TAS**: every "Save and play" session with the Godot renderer is recorded from boot to
  `%LOCALAPPDATA%\RE-INTEGRAL\tas\<date-time>.tas`. Beside it, `<name>.tas.session\` holds the exact
  engine arguments, the launcher settings (`session.json`) and a copy of the memory cards as they
  were when the session started.
- **Replay TAS…**: pick a `.tas`. The game boots with the recorded arguments, from copies of the
  recorded cards in `tas\replays\<name>-<time>\` (your own saves are never touched), and plays
  itself. When the recording ends (or diverges) you get the controls back.
- **Replay TAS on the monitor**: the replay runs without a headset (Godot in desktop mode; the engine
  still runs in VR mode and uses the recorded head and hand poses).

Command line, for automated analysis:

```
RE-INTEGRAL.exe --replay-tas <file.tas> [--headset] [--data-dir <folder>]
```

## What is recorded

`src/mgs_input_movie.c` + `src/mgs_input_log.c` (the original input-movie system) record one `P`
line per pad sample: both controller packets and a 22-field game checkpoint (game tick, stage,
position, health, item, weapon, ammo, alert, inventory checksum, ...). A replay compares every
checkpoint and stops at the first divergence with the field that differs.

VR adds `R <operation> <hex>` lines (`src/mgs_godot_tas.c`): every Godot reply that changes game
state (VR pose, hand requests, Godot menu actions) is held by the transport hook and handed to the
game at the next pad sample, where it is recorded. A replay drops the live Godot replies and
delivers the recorded ones at the same samples, so the headset and socket timing no longer matter.

A recording killed during a freeze has no `E` footer; its replay runs to the last complete sample,
prints `[input] END of an unfinished recording`, then continues live.

Engine options: `--record-input`, `--replay-input`, `--input-identity` (sha256 of `session.json`),
`--input-continue 1` (continue live after the movie ends or fails instead of exiting).
Recording uses the deterministic game clock (like "Faster map loading").
A native restart (exit code 75) ends the recording; the next process is not recorded.

## Freeze watchdog

`src/mgs_watchdog_win32.c` runs in every session. When the game thread stops beating for 2 s, it
writes `<movie>.freeze-N.txt` (or `logs/session-<time>.freeze-N.txt` without a movie) with the stage,
VSync and movie position and whether the game thread is blocked on the Godot socket, plus
`*-native.dmp` (game threads) and `*-godot.dmp` (renderer threads, via `MGS_GODOT_PID` from the
launcher). At most 5 reports per session; "[watchdog] Game resumed after N ms" is logged when it
recovers. Symbolize native dumps with llvm-symbolizer as for the exit dumps.
