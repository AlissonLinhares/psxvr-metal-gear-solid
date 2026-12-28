<p align="center">
  <img src="assets/branding/psx-vr-logo-banner.svg" alt="PSXVR: Metal Gear Solid" width="800">
</p>

# PSXVR: Metal Gear Solid Integral

> [!IMPORTANT]
> **This project is in development.** A preview build is available in
> [Releases](../../releases). To hear about the full release and follow the news,
> subscribe to the [YouTube channel](https://www.youtube.com/@alissonlinhares).

**PSXVR: Metal Gear Solid Integral** is a VR mod for the PlayStation version of
*Metal Gear Solid: Integral*.

Unlike the BONEWORKS mod and the other mods available, this one lets you play
the **original** Metal Gear Solid entirely in VR, with modern features and
shooting mechanics. It lets you experience the original PlayStation 1 game in
virtual reality.

This project was made by a Metal Gear Solid fan who always dreamed of playing
this game in VR. It is a tribute to the original, made with a lot of care for
everyone who grew up sneaking through Shadow Moses. I hope you like it!

- This mod is unofficial and is not supported by, endorsed by, or affiliated
  with Konami in any way.
- You need your own original Japanese discs to play. No game content is
  included: all assets are extracted from your discs.
- To play, select your two discs in the launcher and press **Play**.

## How to play

![How to play in six steps, explained below](docs/images/how-to-play.png)

<details>
<summary><b>Step-by-step instructions</b></summary>

### 1. Download the launcher

You need a Windows PC. Download `psxvr_mgs_preview.exe` from the **Preview Build** in
[Releases](../../releases) and put it in a folder of its own. It is a single file,
so there is nothing to install.

### 2. Install SteamVR and connect your headset

Install [Steam](https://store.steampowered.com/about/) on your PC, then install
[SteamVR](https://store.steampowered.com/app/250820/SteamVR/) from it. SteamVR
runs on the PC, not on the headset.

- **Quest 1, 2 or 3:** connect the headset to the PC with Steam Link, Meta Quest
  Link, Air Link or Virtual Desktop, whichever your Quest supports.
- **Other headsets:** any headset that works with SteamVR will do.

SteamVR is the simplest choice, but not the only one. The mod uses OpenXR, so you
can also use Meta Quest Link, Air Link, Virtual Desktop or Windows Mixed Reality as
the OpenXR runtime. In that case, start it instead of SteamVR in step 5.

### 3. Get your disc images

You need images of your own discs, from this exact version of the game:

**Metal Gear Solid: Integral**, the original Japanese PlayStation release (NTSC-J,
Konami, June 1999).

| Disc | Serial number | Needed |
| --- | --- | --- |
| **Disc 1** | `SLPM-86247` | Yes |
| **Disc 2** | `SLPM-86248` | Yes |
| **Disc 3** (VR-Disc) | `SLPM-86249` | No |

The serial number is printed on the disc. *Metal Gear Solid* without "Integral",
and the American and European versions, do not work. Later Japanese reissues, such
as *Konami the Best* (`SLPM-86470`), have not been tested.

The launcher accepts CUE/BIN, CHD, or a raw BIN, IMG or ISO (2352 bytes per
sector). If your images are in a ZIP or RAR file, extract them first.

<details>
<summary><b>Check that your images are the tested version</b></summary>

These are the BIN files that the mod was tested with:

| Disc | Size in bytes | SHA-256 |
| --- | --- | --- |
| **Disc 1** | 719,667,312 | `9b4c110591cc11126168612ce646d74c94478ef1ebb508509feb4ff0bb69a0e5` |
| **Disc 2** | 745,788,624 | `aa57800395cb552c1fe860832846e5ff4d8d050febdff1a8d3ed2936c849a339` |

To see the SHA-256 of your file, run this in PowerShell:

```powershell
Get-FileHash "Disc 1.bin"
```

An image with a different SHA-256 can still work. The launcher checks both discs
when you press **Play** and tells you if one is not accepted.

</details>

### 4. Put everything in the same folder

Put the disc images next to `psxvr_mgs_preview.exe`. If you use CUE/BIN, keep each CUE
with its BIN. The folder should look like this (your file names can be
different):

```text
PSXVR/
  psxvr_mgs_preview.exe
  Disc 1.cue
  Disc 1.bin
  Disc 2.cue
  Disc 2.bin
```

### 5. Open SteamVR

Turn on your headset, connect it to the PC and open SteamVR. Wait until SteamVR
shows that the headset and both controllers are ready.

### 6. Open the launcher and play

Double-click `psxvr_mgs_preview.exe`. The launcher finds the two discs by itself. If it
does not, choose them with **Browse…** in the **Discs and display** tab. Then
press **Play** and put on your headset.

The first time you open the launcher, it unpacks about 290 MB of files. The first
time you press **Play**, it also prepares your discs, which takes a few minutes and
uses about 650 MB more. Each of these happens only once.

</details>

## Launcher

### 1. Discs and display

![Launcher, Discs and display tab](docs/images/launcher-discs-and-display.png)

<details>
<summary><b>What each Discs and display option does</b></summary>

| Option | What it does |
| --- | --- |
| **Disc 1** and **Disc 2** | The images of your two discs: CUE/BIN, CHD, or a raw BIN, IMG or ISO. Discs in the same folder as the launcher are found automatically. |
| **Output resolution** | The resolution of the game window on your monitor. |

</details>

### 2. VR

![Launcher, VR tab](docs/images/launcher-vr.png)

<details>
<summary><b>What each VR option does</b></summary>

| Option | What it does |
| --- | --- |
| **Left stick walks towards** | *Head*: you walk where you look. *Controller*: you walk where the left controller points. |
| **Right stick turning** | *Smooth*: you turn continuously. *Snap*: you turn in 30° steps. |
| **Height adjustment** | Raises or lowers your view, up to 50 cm. Raise it if your feet sink into the floor. |
| **Room-scale** | Snake follows you when you step physically. |
| **Snake's body** | Shows your arms, chest and legs. When off, you see only the gloves. |

**Gameplay** has two modes. **Nostalgic (Recommended)**, the default, makes minimal
changes to the original gameplay and is the best choice for beginners.
**Modern VR (Experimental)** lets you choose these changes:

| Modern VR option | What it does |
| --- | --- |
| **Headshots** | One bullet to the head kills a guard. Enemies only. |
| **No damage cooldown** | Guards keep taking damage while they react to a hit, fall or get up. Enemies only. |
| **Longer enemy vision and attack range** | Guards and cameras see and attack from farther away. The radar stays the same. |
| **Soldiers hear unsuppressed firearms anywhere** | Every guard in the level hears an unsuppressed shot. Those within 20 m raise the alarm, and the others come to investigate. |
| **Destroyed cameras make guards investigate** | Guards who hear a camera being destroyed come to look, without raising the alarm. |
| **Any firearm can destroy cameras** | Bullets destroy cameras too. In the original, only explosives do. |

</details>

### 3. Extras

![Launcher, Extras tab](docs/images/launcher-extras.png)

<details>
<summary><b>What each Extras option does</b></summary>

| Option | What it does |
| --- | --- |
| **All weapons and items** | Gives you every weapon and item. |
| **Start level** | Starts from the title screen, as usual, or straight from the level you choose. |
| **Record gameplay** | Records the session as MP4 videos of 5 minutes each. |
| **Record my voice too** | Also records your microphone, as a separate WAV file beside each video. |
| **Save recordings in** | The folder for your recordings. |

</details>

## Controls

<table>
  <tr>
    <td><img src="renderers/godot/project/vr_models/items/manual_pages/manual_page_02.png" alt="Left hand controls"></td>
    <td><img src="renderers/godot/project/vr_models/items/manual_pages/manual_page_03.png" alt="Right hand controls"></td>
  </tr>
  <tr>
    <td><img src="renderers/godot/project/vr_models/items/manual_pages/manual_page_04.png" alt="Body, front: where items and weapons go"></td>
    <td><img src="renderers/godot/project/vr_models/items/manual_pages/manual_page_05.png" alt="Body, side: radar, backpack and items for the eyes"></td>
  </tr>
  <tr>
    <td><img src="renderers/godot/project/vr_models/items/manual_pages/manual_page_06.png" alt="Punch and knock on walls"></td>
    <td><img src="renderers/godot/project/vr_models/items/manual_pages/manual_page_07.png" alt="Items to hold, throw and attach"></td>
  </tr>
  <tr>
    <td><img src="renderers/godot/project/vr_models/items/manual_pages/manual_page_08.png" alt="Grab and choke a guard"></td>
    <td><img src="renderers/godot/project/vr_models/items/manual_pages/manual_page_09.png" alt="Throw and drag a guard"></td>
  </tr>
  <tr>
    <td><img src="renderers/godot/project/vr_models/items/manual_pages/manual_page_10.png" alt="SOCOM"></td>
    <td><img src="renderers/godot/project/vr_models/items/manual_pages/manual_page_11.png" alt="FA-MAS"></td>
  </tr>
  <tr>
    <td><img src="renderers/godot/project/vr_models/items/manual_pages/manual_page_12.png" alt="MP5 SD"></td>
    <td><img src="renderers/godot/project/vr_models/items/manual_pages/manual_page_13.png" alt="PSG1"></td>
  </tr>
  <tr>
    <td><img src="renderers/godot/project/vr_models/items/manual_pages/manual_page_14.png" alt="M60 on the escape jeep"></td>
    <td><img src="renderers/godot/project/vr_models/items/manual_pages/manual_page_15.png" alt="Nikita"></td>
  </tr>
  <tr>
    <td><img src="renderers/godot/project/vr_models/items/manual_pages/manual_page_16.png" alt="Stinger"></td>
    <td><img src="renderers/godot/project/vr_models/items/manual_pages/manual_page_17.png" alt="Claymore"></td>
  </tr>
  <tr>
    <td><img src="renderers/godot/project/vr_models/items/manual_pages/manual_page_18.png" alt="Grenade: arm"></td>
    <td><img src="renderers/godot/project/vr_models/items/manual_pages/manual_page_19.png" alt="Grenade: throw"></td>
  </tr>
  <tr>
    <td><img src="renderers/godot/project/vr_models/items/manual_pages/manual_page_20.png" alt="C4"></td>
    <td><img src="renderers/godot/project/vr_models/items/manual_pages/manual_page_21.png" alt="Menus and Codec"></td>
  </tr>
</table>

- **Skip a cutscene:** press A, B, X or Y.
- **Turn the backpack pages:** hold the backpack in one hand. With the other, touch
  an arrow with your index finger, or hold the trigger and drag sideways.
- **MP5 SD:** it replaces the FA-MAS on the Very Easy difficulty.

## Gameplay

[![Watch the gameplay video on YouTube](https://img.youtube.com/vi/3OsjUMidvxE/hqdefault.jpg)](https://www.youtube.com/watch?v=3OsjUMidvxE)

[Watch the gameplay video on YouTube](https://www.youtube.com/watch?v=3OsjUMidvxE)

## Special thanks

This project is based on the initial decompilation and port work of Drommedhar's
[MGS RE-INTEGRAL](https://github.com/Drommedhar/mgs-reintegral).

Thanks also to [FoxdieTeam](https://github.com/FoxdieTeam/mgs_reversing), whose
decompilation of *Metal Gear Solid* recovered the game code that made this
possible.

## License

PSXVR is available under the [MIT License](LICENSE), within the scope stated
there. It does not cover the original game, its recovered code, or third-party
material, which keep their own terms. See
[sources and licenses](docs/THIRD_PARTY.md).
