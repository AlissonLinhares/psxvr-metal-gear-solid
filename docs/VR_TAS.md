# VR TAS recordings and the freeze watchdog

## Using it

The launcher no longer records or replays TAS files. The engine options below remain for
development: start the game with them directly, with the settings and memory cards of the
recording.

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
A native restart (exit code 75) ends the recording.

## Freeze watchdog

`src/mgs_watchdog_win32.c` runs in every session. When the game thread stops beating for 2 s, it
writes `<movie>.freeze-N.txt` (or `logs/session-<time>.freeze-N.txt` without a movie) with the stage,
VSync and movie position and whether the game thread is blocked on the Godot socket, plus
`*-native.dmp` (game threads) and `*-godot.dmp` (renderer threads, via `MGS_GODOT_PID` from the
launcher). At most 5 reports per session; "[watchdog] Game resumed after N ms" is logged when it
recovers. Symbolize native dumps with llvm-symbolizer as for the exit dumps.
