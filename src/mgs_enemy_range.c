#include "mgs_enemy_range.h"

#include "mgs_vr_experience.h"

#include <limits.h>

int MgsEnemyRangeEnabled(void)
{
    return MgsModern(MGS_MODERN_ENEMY_RANGE) != 0;
}

int MgsEnemyRange(int original)
{
    if (original <= 0 || !MgsEnemyRangeEnabled())
        return original;
    if (original > INT_MAX / MGS_ENEMY_RANGE_SCALE)
        return INT_MAX;
    return original * MGS_ENEMY_RANGE_SCALE;
}
