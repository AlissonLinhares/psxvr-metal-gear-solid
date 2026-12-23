#ifndef MGS_MODERN_HEARING_H
#define MGS_MODERN_HEARING_H

/*
 * Modern VR Experience, "Soldiers more sensitive to noise" (launcher VR tab,
 * MGS_MODERN_HEARING in mgs_vr_experience.h).
 *
 * The original game makes a noise (game/g_macro.h GM_SetNoise) for every shot. An unsuppressed
 * SOCOM or FA-MAS shot has power 200 and a guard hears it only within 8000 units
 * (COM_NOISEMODE_DIS, enemy/enemy.c; the zako guards use 8000 directly). The PSG1 shot has
 * power 100, the footstep noise, heard only by the nearest guard with a short walk to it.
 *
 * With the option on, an unsuppressed firearm shot (SOCOM without suppressor, FA-MAS, PSG1, the
 * VR dual wield's second gun and the VR M60) is a gunshot every living guard of the level hears,
 * at any distance: the PSG1 shot gets the gunshot power 200 too. The suppressed SOCOM, the
 * MP5 SD, the empty click, explosions, footsteps and the radar are unchanged. With the option off
 * (Nostalgic Experience, or the box unticked) every call returns the original values.
 */

#define MGS_HEARING_GUNSHOT_POWER 200
/* A shot's noise lasts 2 frames (GM_SetNoise length 2, cleared by game/gamed.c); the latch
 * allows a little more, so a frame that runs the guards after the weapon still sees it. */
#define MGS_HEARING_SHOT_FRAMES 3

/* Forget the last shot (tests, new process). */
void MgsHearingReset(void);

/*
 * An unsuppressed firearm fired at (x, y, z) on game frame `tick` with the original noise power
 * `power`. Returns the power to give GM_SetNoise: `power` with the option off, the gunshot
 * power with it on (the shot is then remembered as one the whole level hears).
 */
int MgsHearingShot(int power, int x, int y, int z, int tick);

/*
 * The noise now in the air (GM_NoisePower, GM_NoisePosition) on frame `tick`: nonzero when it
 * is such a gunshot, which every guard hears whatever the distance.
 */
int MgsHearingLevelWide(int power, int x, int y, int z, int tick);

/*
 * How a guard reacts to the noise he heard (enemy/think.c and the stage guards' own). With the
 * option on, an unsuppressed shot (level_wide) less than MGS_HEARING_ALARM_DISTANCE away raises
 * the alarm, by the original reaction to a shot (the original hears it only within 8000: in VR
 * Snake shoots from much farther; Alisson 2026-12-23). A farther one is investigated like a
 * footstep: the guard puts up "?" and walks to the spot (Alisson 2026-12-20). An explosion
 * (power 255) keeps its power and so the original reaction: every awake guard of the map area
 * hears it at any distance, puts up "!" and raises the alarm (alert level 255). Anything else,
 * or the option off, keeps its own power too. dx, dy, dz: from the guard to the noise.
 */
#define MGS_HEARING_ALARM_DISTANCE 20000 /* 1000 = 1 m */
#define MGS_HEARING_INVESTIGATE_POWER 100
#define MGS_HEARING_EXPLOSION_POWER 255
int MgsHearingReactPower(int power, int level_wide, int dx, int dy, int dz);

#ifdef MGS_NATIVE
/* Vendor call sites: `pos` is an SVECTOR *, the original noise position. */
#define MGS_GUNSHOT_NOISE(power, pos) MgsHearingShot((power), (pos)->vx, (pos)->vy, (pos)->vz, GV_Time)
#define MGS_NOISE_HEARD_EVERYWHERE() \
    MgsHearingLevelWide(GM_NoisePower, GM_NoisePosition.vx, GM_NoisePosition.vy, GM_NoisePosition.vz, GV_Time)
/* Only inside a guard's own functions: `work` is the guard. */
#define MGS_NOISE_REACT_POWER() \
    MgsHearingReactPower(GM_NoisePower, MGS_NOISE_HEARD_EVERYWHERE(), \
                         GM_NoisePosition.vx - work->control.mov.vx, \
                         GM_NoisePosition.vy - work->control.mov.vy, \
                         GM_NoisePosition.vz - work->control.mov.vz)
#endif

#endif
