#include "mgs_modern_hearing.h"

#include "mgs_vr_experience.h"

static struct {
    int valid;
    int x, y, z;
    int tick;
} shot;

void MgsHearingReset(void)
{
    shot.valid = 0;
}

int MgsHearingShot(int power, int x, int y, int z, int tick)
{
    if (!MgsModern(MGS_MODERN_HEARING))
        return power;
    shot.valid = 1;
    shot.x = x;
    shot.y = y;
    shot.z = z;
    shot.tick = tick;
    return MGS_HEARING_GUNSHOT_POWER;
}

int MgsHearingLevelWide(int power, int x, int y, int z, int tick)
{
    int age;

    if (!shot.valid || power != MGS_HEARING_GUNSHOT_POWER || !MgsModern(MGS_MODERN_HEARING))
        return 0;
    /* Another power-200 noise (a Stinger launch) elsewhere, or a shot long gone, keeps the
     * original distance rule. */
    if (x != shot.x || y != shot.y || z != shot.z)
        return 0;
    /* Unsigned difference: the game clock may wrap. */
    age = (int)((unsigned)tick - (unsigned)shot.tick);
    return age >= 0 && age <= MGS_HEARING_SHOT_FRAMES;
}

int MgsHearingReactPower(int power, int level_wide, int dx, int dy, int dz)
{
    long long distance2 = (long long)dx * dx + (long long)dy * dy + (long long)dz * dz;

    if (level_wide && power == MGS_HEARING_GUNSHOT_POWER &&
        distance2 >= (long long)MGS_HEARING_ALARM_DISTANCE * MGS_HEARING_ALARM_DISTANCE)
        return MGS_HEARING_INVESTIGATE_POWER;
    return power;
}
