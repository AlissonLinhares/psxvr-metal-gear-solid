#include "mgs_modern_damage.h"

#include "mgs_vr_experience.h"

int MgsModernNoDamageCooldown(void)
{
    return MgsModern(MGS_MODERN_NO_DAMAGE_COOLDOWN);
}

unsigned MgsModernReactionClass(unsigned target_class, int vital)
{
    if (vital > 0 && MgsModernNoDamageCooldown())
        return target_class | MGS_MODERN_TARGET_POWER;
    return target_class;
}

int MgsModernDownedHit(unsigned damaged, int vital)
{
    if (!(damaged & MGS_MODERN_TARGET_POWER) || !MgsModernNoDamageCooldown())
        return MGS_MODERN_DOWN_NONE;
    return vital > 0 ? MGS_MODERN_DOWN_HIT : MGS_MODERN_DOWN_LETHAL;
}
