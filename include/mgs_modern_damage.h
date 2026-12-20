#ifndef MGS_MODERN_DAMAGE_H
#define MGS_MODERN_DAMAGE_H

/* Modern VR "No damage cooldown (enemies only)".
 *
 * The original soldiers drop TARGET_POWER while they react to a hit: the frame the hit is
 * read, the whole knock-back, the time lying on the floor and the time getting up. Shots that
 * land in that window are lost. With the feature on, a living soldier keeps TARGET_POWER in
 * those states, and a hit that lands while he is down is applied: a lethal one kills him where
 * he lies, any other one only costs health. Snake, bosses and allies are unchanged.
 *
 * The functions take plain values so they can be tested without the game headers; the vendor
 * code passes TARGET fields (class, vital, damaged). */

/* TARGET_* bits used here, as defined in game/g_define.h. */
#define MGS_MODERN_TARGET_AVAIL 0x0001u
#define MGS_MODERN_TARGET_POWER 0x0004u

enum {
    MGS_MODERN_DOWN_NONE = 0,   /* no hit, or the feature is off */
    MGS_MODERN_DOWN_HIT = 1,    /* hit taken while down, soldier still alive */
    MGS_MODERN_DOWN_LETHAL = 2, /* hit taken while down, soldier dead */
};

/* Nonzero when the launcher turned the feature on (Modern VR + its sub-option). */
int MgsModernNoDamageCooldown(void);

/* The class an enemy keeps while it reacts to a hit: `target_class` plus TARGET_POWER when the
 * feature is on and the enemy is alive (vital > 0). Unchanged otherwise. */
unsigned MgsModernReactionClass(unsigned target_class, int vital);

/* What a hit means in a state with no damage handling (lying, getting up). `damaged` is the
 * TARGET damaged bits. The caller clears TARGET_POWER from damaged and resets damage when the
 * result is not MGS_MODERN_DOWN_NONE. */
int MgsModernDownedHit(unsigned damaged, int vital);

#endif
