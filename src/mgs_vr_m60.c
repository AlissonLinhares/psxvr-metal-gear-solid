#include "mgs_vr_m60.h"

#include <string.h>

static int gunner_tick;
static int gunner_seen;
static int gunner_half;

void MgsVrM60Reset(void)
{
    gunner_tick = 0;
    gunner_seen = 0;
    gunner_half = 0;
}

void MgsVrM60MarkGunner(int tick, int half_scale)
{
    gunner_tick = tick;
    gunner_seen = 1;
    gunner_half = half_scale != 0;
}

int MgsVrM60Gunner(int tick)
{
    return gunner_seen && tick - gunner_tick >= 0 && tick - gunner_tick <= 1;
}

int MgsVrM60Available(int tick)
{
    return MgsVrM60Gunner(tick);
}

unsigned MgsVrM60ViewFlags(int tick)
{
    int gunner = MgsVrM60Gunner(tick);

    return (MgsVrM60Available(tick) ? MGS_VR_VIEW_M60 : 0u) | (gunner ? MGS_VR_VIEW_M60_GUNNER : 0u) |
           (gunner && gunner_half ? MGS_VR_VIEW_M60_HALF : 0u);
}

static int HalfScene(int tick)
{
    return MgsVrM60Gunner(tick) && gunner_half;
}

int MgsVrM60FlashScale(int tick)
{
    return HalfScene(tick) ? MGS_VR_M60_FLASH_SCALE / 2 : MGS_VR_M60_FLASH_SCALE;
}

int MgsVrM60SmokeAhead(int tick)
{
    return HalfScene(tick) ? 250 : 500;
}

int MgsVrM60RoadShown(int relative, int vr)
{
    int more = vr ? MGS_VR_M60_ROAD_MORE : 0;

    return relative >= 4 - more && relative < 12 + more;
}

int MgsVrM60Shots(int second_weapon, int (*take)(void))
{
    int shots;

    if (second_weapon != MGS_VR_M60 || !take)
        return 0;
    shots = take();
    if (shots < 0)
        return 0;
    return shots > MGS_VR_M60_SHOTS_MAX ? MGS_VR_M60_SHOTS_MAX : shots;
}
