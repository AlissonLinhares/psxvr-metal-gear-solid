# Player guide: play RE:INTEGRAL and install mods

This guide covers the 0.3.0 game and SDK packages. Both include the same
launcher and gameplay host; the SDK adds authoring tools. The separately released
native **0.2.0-alpha.1** package has its own [alpha guide](ALPHA.md); it does not
include the Godot editor or Godot visual mods.

For making mods, use the [mod creator guide](MOD_CREATOR_GUIDE.md).

## What you need

- 64-bit Windows 10 22H2 or Windows 11, with .NET Framework 4.8 for the launcher.
- A GPU and current driver capable of running Godot's Vulkan Forward+ renderer.
  The preserved Legacy renderer uses Direct3D 12. Hardware coverage is still
  being tested; a steady frame rate on every GPU is not established.
- Your Japanese Integral campaign discs: Disc 1 (`SLPM-86247`) and Disc 2
  (`SLPM-86248`); see [disc images](#disc-images).
- Space for the extracted SDK, locally prepared game content and your mods.
  Large replacement maps also need space for their Godot import caches.

Game files are not included. Other regional releases are
not substitutes for the Integral gameplay discs. The VR disc is optional for
preparation; this guide covers the campaign, not VR Missions playability.
Missing Godot, PowerShell and Python tools download on first use with pinned
checksum verification, then work offline. Initial setup needs internet access;
no compiler or separate Python installation is needed.

## Disc images

The launcher and the game read the contents of the image; the extension does not
matter. They accept CHD and raw images with complete sectors:

| Image | Accepted |
| --- | --- |
| CUE + BIN/IMG (single track, MODE2/2352) | Yes. Select the **CUE** and keep the BIN where it says. |
| BIN, IMG, ISO or MDF with 2352 bytes per sector | Yes, selected directly. |
| The same with subchannel data (2448 bytes per sector) | Yes, selected directly. |
| CHD made from a raw image (`chdman createcd`) | Yes, selected directly. |
| ISO with 2048 bytes per sector ("cooked") | No. It lacks the sector data that holds the sound of the movies. |
| ECM, PBP | No. Convert them to CUE/BIN first. |

An image that cannot be used is refused before the game starts, with the reason.
**Prepare.cmd** still needs CUE/BIN; `chdman extractcd` converts a CHD.

## First launch

1. Extract the **entire game or SDK ZIP** into a writable folder. Keep its subfolders
   together; copying only `RE-INTEGRAL.exe` is insufficient.
2. Open **Prepare.cmd**. Select both campaign CUE files together. Preparation
   reads your discs and creates local map/model/texture previews. Let it finish
   before starting the game. Keep the source disc images available afterwards.
3. Open **Play.cmd**. It installs missing runtime tools before opening the
   launcher. Once setup is complete, `RE-INTEGRAL.exe` also works directly.
4. In **Discs and display**, select Disc 1 and Disc 2 and choose the output
   resolution.
5. In **VR**, choose how you walk and turn, room-scale movement and the height
   adjustment.
6. Start your OpenXR runtime (SteamVR, Meta Quest Link, Virtual Desktop…) and
   click **Play**. Your choices are saved at the same time.

**Extras** has *All Weapons and Items*, *Start Level* (the first entry is the
normal start from the title) and *Record gameplay* with its folder and your voice.
Closing the launcher while you play also closes the game: save first.

The first launch can take a minute or more while Godot imports its assets. The launcher shows preparation/import status and elapsed time.
Later launches reuse the cache where possible. Startup checks show their status
to the left of the outline animation. During scene loading, the animation
appears in the lower-right after a short delay and disappears when ready.
Scene transitions show no progress text. Sounds continue through renderer waits
unless the original game stops or ends them. The animation is by
**Irbif (u/Irbif)**; see the [artist credit](THIRD_PARTY.md#tooling-and-local-content).

Normal launcher sessions disable automatic image captures and ignore inherited
capture/probe environment settings.

## Visual mods

The VR launcher does not load visual mods. Use the SDK editor to test and author
them: [Godot modding](GODOT_MODDING.md).

## Controls and menus

Keyboard bindings use physical SDL key positions. These labels are for a
QWERTY keyboard; the Square key is labelled **Y** on German QWERTZ keyboards.

| PlayStation input | Keyboard | Xbox-style gamepad |
| --- | --- | --- |
| D-pad | Arrow keys | D-pad |
| Circle | D | B |
| Cross | X | A |
| Square | Z | X |
| Triangle | S | Y |
| L1 / R1 | Q / R | LB / RB |
| L2 / R2 | W / E | LT / RT |
| Start | Enter | Menu / Start |
| Select | Backspace | View / Back |

**Circle confirms and Cross cancels** in Integral menus: **D/B to confirm,
X/A to cancel**. Enter/Start follows the native menu context; it is not a
universal confirm button. Inventory retains the original hold-button behavior:
hold L2 or R2 to open the corresponding menu, select, then release to equip.

- **F4** toggles fullscreen; **Escape** quits the game.
- There is one controller port. Psycho Mantis no longer asks for port 2: the
  game treats your controller as the second one for the whole fight.
- The output resolution is chosen in the launcher. **Options → Screen** is the
  original screen position adjustment.

## Saves, languages and updates

Use the game's ordinary save/load actions. Godot scene mode presents a flat
saved-game list and **New Save**, backed by the existing native memory-card
storage. Changing the renderer does not create a new save format.

The launcher stores its profile outside the installation:

| Location under `%LOCALAPPDATA%\RE-INTEGRAL` | Contents |
| --- | --- |
| `settings.xml` | Disc paths and launcher settings |
| `bu00`, `bu10` | Native memory-card save directories |
| `logs` | Native game, Godot and import logs |
| `godot-projects` | Prepared runtime projects and import caches |

Back up `bu00` and `bu10` while the game is closed. These directories are not emulator `.mcr` images. Editor
**Run** sessions use separate test folders and do not automatically contain
your launcher saves.

For optional US English or German text/speech from your own matching regional
discs, the source checkout has a command-line importer; the launcher does not
use language packs. Coverage is partial. See [language installation](LANGUAGES.md).

For an SDK update, extract the new package into a separate folder, follow its
preparation instructions and launch from that folder. The normal launcher
profile survives. Keep your old SDK and mod ZIPs until the update works for
you. Creators should also back up their editable workspaces before moving to
a new SDK; those live inside the old SDK folder.

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| The launcher refuses a disc image | The message says why. See [disc images](#disc-images). |
| Godot says prepared content is missing | Run this SDK's **Prepare.cmd** with both campaign discs. Selecting disc paths in the launcher alone does not prepare Godot content. |
| First launch takes a long time | The top banner shows the current work and a progress bar. Measurable phases show a fraction; a large scene import uses an animated bar and elapsed time because Godot provides no meaningful percentage during that step. The animation is not an estimate of remaining time. Imports are cached for later launches; inspect the `logs` folder if an error appears. |
| Menu buttons seem reversed | Integral uses Circle/B/D for confirm and Cross/A/X for cancel. If these still misbehave, report the input device and exact menu. |
| Low FPS or camera jitter | Compare with the editor closed and record the resolution; closing the editor is a diagnostic, not proof of the cause. |
| Game closes or freezes | Open `%LOCALAPPDATA%\RE-INTEGRAL\logs`. Keep the newest native log and matching `godot-*` logs, including import logs if startup failed. Note the exit code shown by the launcher. |

Development builds still need broader Godot campaign, controller and performance
testing. SDK19 fixes a native shading failure reproduced from the docks elevator
crash dump; **human elevator retesting is still pending**. A short successful
run does not establish full playability.

When reporting a problem, include the SDK/build version, renderer mode, mod names
and versions, Windows/GPU/controller details, the last action before the problem,
and relevant logs. Review logs for private paths before sharing. Do not attach
disc images, extracted game data or imported language packs.
