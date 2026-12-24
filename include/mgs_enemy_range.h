#ifndef MGS_ENEMY_RANGE_H
#define MGS_ENEMY_RANGE_H

/*
 * Modern VR Experience: "Increase soldiers' and cameras' vision and attack range"
 * (launcher sub-option, environment MGS_MODERN_ENEMY_RANGE=1). Alisson 2026-12-19 chose
 * soldiers and cameras only (fixed cameras and gun cameras); bosses and vehicles keep the
 * original values.
 *
 * Only the distance tests are scaled: the sight checks, the soldiers' firing range and the
 * reach of their bullets. Cameras use MgsEnemyRange (twice as far). Soldiers see only 4 to 6 m
 * in the original, so twice that was still short (Alisson 2026-12-23: "the enemies did not see
 * from afar and did not attack"): they use MgsSoldierRange, five times as far, and shoot from
 * where they see him (MgsSoldierInRange) instead of running up to their chase distance first.
 * The height difference they see across is only doubled (one storey). The radar cones are built from the unscaled values
 * (RADAR_SIGHT_PARAM.dis), so the radar stays the same.
 */

#define MGS_ENEMY_RANGE_SCALE 2
#define MGS_SOLDIER_RANGE_SCALE 5

/* Non-zero when the sub-option is on (Modern VR Experience with this box ticked). */
int MgsEnemyRangeEnabled(void);

/* The distance a sight, firing or bullet-reach test uses in place of the original one:
 * the original times MGS_ENEMY_RANGE_SCALE when enabled, else unchanged. Zero and negative
 * distances (a guard whose vision is switched off) stay as they are. */
int MgsEnemyRange(int original);

/* The same for a soldier's sight, firing and bullet-reach distances: MGS_SOLDIER_RANGE_SCALE. */
int MgsSoldierRange(int original);

/* Non-zero when a soldier who sees Snake (`sees`) `distance` away attacks from there: only with
 * the option on, within the scaled `shoot_range`. The original compares the distance with the
 * soldier's chase distance (2.5 to 8 m) and makes him run up to it; that test stays. */
int MgsSoldierInRange(int distance, int shoot_range, int sees);

/*
 * The cinema screen: script cameras and scenes during play, where the pad is taken from the
 * player but the guards go on. With their long sight they found Snake standing there and killed
 * him before the player had him back (heliport s01a, seen from 24.8 m; Alisson 2026-12-24). So
 * with the option on, soldiers and cameras do not see Snake while that screen is on, however
 * near. With it off the original scenes are untouched.
 */

/* Is this the cinema screen? `gameplay`: VR's first-person view is on; `flat`: play itself is on
 * the flat screen (a native view of Snake's own eyes, or first person switched off), so only
 * `scripted` (a demo or a script has the pad) makes it a scene. */
int MgsEnemyCinema(int vr, int gameplay, int flat, int scripted);

/* game/camera.c, every frame. */
void MgsEnemySetCinema(int on);

/* Non-zero while no soldier or camera may see Snake. */
int MgsEnemyBlind(void);

/* The same for the stage's own surveillance camera (enemy/camera2.c). The one of the
 * communication tower (s11a) must see Snake in its scene: that raises the alarm the chase up
 * the stairs waits for. `stage`: GM_GetArea(0). */
int MgsStageCameraBlind(const char *stage);

/* Snake's distance for a blind soldier: some attack a near Snake without looking. */
#define MGS_ENEMY_BLIND_DISTANCE 30000

#endif
