#ifndef MGS_VR_GUARD_RETURN_H
#define MGS_VR_GUARD_RETURN_H

/*
 * VR: where a dead guard comes back during an alert (enemy/check.c).
 *
 * The original walks the zones from Snake to the stage's entry zone and takes the first one that
 * is off the 4:3 screen (HZD_BoundOutZone). Under the original's high camera that is far away. In
 * the headset it is anywhere outside about 31 degrees of the view: at its sides, or right behind
 * the player. In VR the same walk is made with a stricter test. In order:
 *
 *   1. the first zone out of the headset's view and MGS_VR_RETURN_NEAR away from Snake;
 *   2. the farthest zone out of view, if it is at least MGS_VR_RETURN_CLOSE away;
 *   3. the farthest zone of the walk.
 *
 * Only zones the original could have taken are used (the same walk, the same minimum route), so a
 * guard never comes back somewhere the stage does not lead to Snake from. How many guards come
 * back, and when, is not touched. Stages with their own guards (animal/zako*, s03d, s19a) do not
 * use this. Without VR or without a headset pose the original zone is kept.
 */

#include "libgv/libgv.h"
#include "libhzd/libhzd.h"

#define MGS_VR_RETURN_NEAR 6000  /* native units; a guard is about 1700 tall */
#define MGS_VR_RETURN_CLOSE 3000
#define MGS_VR_RETURN_VIEW 800   /* half of the view kept clear, 4096 = 360 degrees: 70 degrees */
#define MGS_VR_RETURN_ROUTE 200  /* HZD_BoundOutZone's minimum route in enemy/check.c */

/* `original` is HZD_BoundOutZone's answer for the same walk; returned when VR has no say. */
int MgsVrGuardReturnZone(HZD_HDL *hzd, int from, int to, const SVECTOR *player, int original);

#endif
