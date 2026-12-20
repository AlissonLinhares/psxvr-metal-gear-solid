#ifndef MGS_ENEMY_RANGE_H
#define MGS_ENEMY_RANGE_H

/*
 * Modern VR Experience: "Increase soldiers' and cameras' vision and attack range"
 * (launcher sub-option, environment MGS_MODERN_ENEMY_RANGE=1). Alisson 2026-12-19 chose
 * soldiers and cameras only (fixed cameras and gun cameras); bosses and vehicles keep the
 * original values.
 *
 * Only the distance tests are scaled: the sight checks, the soldiers' firing range and the
 * reach of their bullets. The radar cones are built from the unscaled values
 * (RADAR_SIGHT_PARAM.dis), so the radar stays the same.
 */

#define MGS_ENEMY_RANGE_SCALE 2

/* Non-zero when the sub-option is on (Modern VR Experience with this box ticked). */
int MgsEnemyRangeEnabled(void);

/* The distance a sight, firing or bullet-reach test uses in place of the original one:
 * the original times MGS_ENEMY_RANGE_SCALE when enabled, else unchanged. Zero and negative
 * distances (a guard whose vision is switched off) stay as they are. */
int MgsEnemyRange(int original);

#endif
