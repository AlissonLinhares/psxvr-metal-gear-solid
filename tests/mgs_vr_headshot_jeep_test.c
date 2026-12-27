/*
 * Modern VR "Head shot (enemies only)" in the escape by jeep (s19b; Alisson 2026-12-26: "the
 * guards of the jeep escape need the head shot"), with the stage's own bullet (jeep/jbullet.c
 * Act), the game's target table and the real life of its guards at every difficulty. The tunnel
 * is built at half size: the head part's matrix is scaled by a half.
 */
#include "mgs_native.h"
#include "../vendor/mgs/source/game/target.c"
#include "../vendor/mgs/source/overlays/s19b/takabe/jeep/jbullet.c"
#undef printf
#undef fprintf
#include "mgs_vr_experience.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

int     GM_PlayerMap = 1, GM_CurrentMap = 1;
SVECTOR DG_ZeroVector, GM_NoisePosition;
static MAP map = { 1 };
static int gone;

MAP *GM_GetMap(int id) { return &map; }
void GV_DestroyActor(void *actor) { gone = 1; }
void GV_AddVec3(SVECTOR *a, SVECTOR *b, SVECTOR *o) { o->vx = a->vx + b->vx; o->vy = a->vy + b->vy; o->vz = a->vz + b->vz; }
void GV_SubVec3(SVECTOR *a, SVECTOR *b, SVECTOR *o) { o->vx = a->vx - b->vx; o->vy = a->vy - b->vy; o->vz = a->vz - b->vz; }

/* ippanhei's head part. */
static DG_MDL  head_model = { 0, 0, -85, -57, -84, 85, 202, 99 };
static DG_OBJ  head;
static TARGET *body, *blast;

/* The two targets jeep_emy.c gives a guard: his life, then the one explosions throw. Half-size
 * guard at the origin, neck at 775; the head leans `lean` along z. */
static void Guard(unsigned options, int life, int lean)
{
    static SVECTOR size = { 150, 500, 150 }, none;
    SVECTOR        at = { 0, 500, 0 };

    GM_InitTargetSystem();
    MgsVrExperienceConfigure(options);
    memset(&head, 0, sizeof(head));
    head.world.m[0][0] = head.world.m[1][1] = head.world.m[2][2] = 2048;
    head.world.t[1] = 775;
    head.world.t[2] = lean;
    head.model = &head_model;
    body = GM_AllocTarget();
    GM_SetTarget(body, TARGET_POWER | TARGET_SEEK, ENEMY_SIDE, &size);
    GM_SetPowerTarget(body, POWER_DECREASE, -1, life, 7, &none);
    GM_SetHeadTarget(body, &head.world);
    GM_MoveTarget(body, &at);
    blast = GM_AllocTarget();
    GM_SetTarget(blast, TARGET_POWER | TARGET_SEEK, ENEMY_SIDE, &size);
    GM_SetPowerTarget(blast, POWER_DECREASE, -1, 100, 0, &none);
    GM_MoveTarget(blast, &at);
}

/* One round along -x from (3000, y, z), as NewJeepBullet makes it; a wall at wall_x (0: none). */
static void Fire(int y, int z, int side, int wall_x)
{
    Work round;

    memset(&round, 0, sizeof(round));
    round.map = 1;
    round.side = side;
    round.life = 64;
    round.range_step = 750;
    round.step.vx = -750;
    round.pos.vx = 3000;
    round.pos.vy = y;
    round.pos.vz = z;
    round.hit_point = round.pos;
    round.hit_point.vx = wall_x ? wall_x : -12000;
    round.hit = wall_x != 0;
    round.hit_dist = 3000 - round.hit_point.vx;
    InitTarget(&round, side);
    gone = 0;
    for (int frame = 0; frame < 40 && !gone; frame++)
        Act(&round);
    assert(gone);
}

static int LifeAfter(unsigned options, int life, int lean, int y, int z, int side, int wall_x)
{
    Guard(options, life, lean);
    Fire(y, z, side, wall_x);
    return body->vital;
}

/* A guard's jeep drifting across, 5 cm a frame, shot at in a picture three frames old. */
static int DriftingGuard(int drift)
{
    Work round;

    Guard(MGS_MODERN_HEADSHOT, 255, 0);
    memset(&round, 0, sizeof(round));
    gone = 0;
    for (int frame = 1; frame < 60 && !gone; frame++)
    {
        SVECTOR at = { 0, 500, drift * frame };

        GM_MoveTarget(body, &at);
        GM_MoveTarget(blast, &at);
        if (frame > 10)
            Act(&round);
        head.world.t[2] = at.vz;
        GM_RememberHeads(frame);
        if (frame == 10)
        {
            GM_SetSeenHeads(7);
            round.map = 1;
            round.side = PLAYER_SIDE;
            round.life = 64;
            round.range_step = 750;
            round.step.vx = -750;
            round.pos.vx = 3000;
            round.pos.vy = 830;
            round.pos.vz = drift * 7;
            round.hit_point = round.pos;
            round.hit_point.vx = -12000;
            round.hit_dist = 15000;
            round.picture = GM_SeenHeads();
            InitTarget(&round, PLAYER_SIDE);
        }
    }
    GM_SetSeenHeads(0);
    GM_SetHeadshotPicture(0);
    return body->vital;
}

int main(void)
{
    const unsigned on = MGS_MODERN_HEADSHOT;

    for (int level = 0; level <= 3; level++)
    {
        int life = 255 + level * 64; /* jeep_emy.c: Easy to Extreme */

        /* One round through the head, wherever on it; half-size box: y 747..891, z -57..64. */
        for (int y = 752; y <= 886; y += 19)
            for (int z = -52; z <= 59; z += 37)
                assert(LifeAfter(on, life, 0, y, z, PLAYER_SIDE, 0) <= 0);
        /* A head leaning out of the body box. */
        assert(LifeAfter(on, life, 230, 830, 235, PLAYER_SIDE, 0) <= 0);
        /* Just outside the half-size head, in the body or the air beside the head: as before. */
        assert(LifeAfter(on, life, 0, 830, 75, PLAYER_SIDE, 0) == life - 64);
        assert(LifeAfter(on, life, 0, 735, 0, PLAYER_SIDE, 0) == life - 64);
        assert(LifeAfter(on, life, 0, 500, 0, PLAYER_SIDE, 0) == life - 64);
        /* The option off, all the others on: the original damage. */
        assert(LifeAfter(MGS_MODERN_ALL & ~on, life, 0, 830, 0, PLAYER_SIDE, 0) == life - 64);
        assert(LifeAfter(MGS_MODERN_ALL & ~on, life, 230, 830, 235, PLAYER_SIDE, 0) == life);
        /* The guards' own rounds never hurt them, and a wall stops ours. */
        assert(LifeAfter(on, life, 0, 830, 0, ENEMY_SIDE, 0) == life);
        assert(LifeAfter(on, life, 0, 830, 0, PLAYER_SIDE, 1000) == life);
    }
    for (int drift = -50; drift <= 50; drift += 25)
        assert(DriftingGuard(drift) <= 0);
    puts("mgs_vr_headshot_jeep_test: ok");
    return 0;
}
