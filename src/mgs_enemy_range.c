#include "mgs_enemy_range.h"

#include "mgs_vr_experience.h"

#include <limits.h>

int MgsEnemyRangeEnabled(void)
{
    return MgsModern(MGS_MODERN_ENEMY_RANGE) != 0;
}

static int Scale(int original, int scale)
{
    if (original <= 0 || !MgsEnemyRangeEnabled())
        return original;
    if (original > INT_MAX / scale)
        return INT_MAX;
    return original * scale;
}

int MgsEnemyRange(int original)
{
    return Scale(original, MGS_ENEMY_RANGE_SCALE);
}

int MgsSoldierRange(int original)
{
    return Scale(original, MGS_SOLDIER_RANGE_SCALE);
}

int MgsSoldierInRange(int distance, int shoot_range, int sees)
{
    return sees && MgsEnemyRangeEnabled() && distance < MgsSoldierRange(shoot_range);
}
