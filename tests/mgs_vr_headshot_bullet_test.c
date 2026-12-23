/*
 * Modern VR "Head shot (enemies only)", with the game's own bullet (okajima/bullet.c Act) and
 * target table (game/target.c): the bullet flies frame by frame at a guard whose head part has
 * the bounds of the real guard model (ippanhei, s01a). Alisson 2026-12-23: "the colliders do not
 * respect the measurements of the head".
 */
#include "mgs_native.h"
#include "../vendor/mgs/source/game/target.c"
#include "../vendor/mgs/source/okajima/bullet.c"
#undef printf
#undef fprintf
#include "mgs_vr_experience.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

#define GUARD ( TARGET_AVAIL | TARGET_POWER | TARGET_CAPTURE | TARGET_PUSH | TARGET_TOUCH | TARGET_SEEK )
#define LIFE 1024

int     GM_PlayerMap = 1, GM_CurrentMap = 1;
SVECTOR DG_ZeroVector, GM_NoisePosition;
static MAP map = { 1 };
static int gone;

MAP *GM_GetMap(int id) { return &map; }
void GV_DestroyActor(void *actor) { gone = 1; }
void GV_AddVec3(SVECTOR *a, SVECTOR *b, SVECTOR *o) { o->vx = a->vx + b->vx; o->vy = a->vy + b->vy; o->vz = a->vz + b->vz; }
void GV_SubVec3(SVECTOR *a, SVECTOR *b, SVECTOR *o) { o->vx = a->vx - b->vx; o->vy = a->vy - b->vy; o->vz = a->vz - b->vz; }

/* The head part (objs[6]) of ippanhei in s01a: from the neck joint, 170 wide, 259 high. */
static DG_MDL head_model = { 0, 0, -85, -57, -84, 85, 202, 99 };
static DG_OBJ heads[2];

/* A guard standing at (x, z), his neck joint at (hx, hy, hz). */
static TARGET *Guard(int index, int x, int z, int hx, int hy, int hz)
{
    static SVECTOR size = { 300, 1000, 300 }, none;
    TARGET        *t = GM_AllocTarget();
    SVECTOR        at = { x, 1000, z };
    DG_OBJ        *head = &heads[index];

    GM_SetTarget(t, GUARD, ENEMY_SIDE, &size);
    GM_SetPowerTarget(t, POWER_DECREASE, -1, LIFE, 10, &none);
    GM_MoveTarget(t, &at);
    memset(head, 0, sizeof(*head));
    head->world.m[0][0] = head->world.m[1][1] = head->world.m[2][2] = 4096;
    head->world.t[0] = hx;
    head->world.t[1] = hy;
    head->world.t[2] = hz;
    head->model = &head_model;
    GM_SetHeadTarget(t, &head->world);
    return t;
}

static void Reset(unsigned options)
{
    GM_InitTargetSystem();
    MgsVrExperienceConfigure(options);
}

/* Fires along -x from (5000, y, z); a wall at wall_x (0: none). side: who shoots. */
static void Fire(int y, int z, int wall_x, int side, int speed)
{
    Work bullet;

    memset(&bullet, 0, sizeof(bullet));
    bullet.map = 1;
    bullet.side = side;
    bullet.damage = 64;
    bullet.length = 9000;
    bullet.speed = speed;
    bullet.step.vx = -speed;
    bullet.pos.vx = 5000;
    bullet.pos.vy = y;
    bullet.pos.vz = z;
    bullet.hitpos = bullet.pos;
    bullet.hitpos.vx = wall_x ? wall_x : -4000;
    bullet.hit = wall_x != 0;
    bullet.hit_dist = 5000 - bullet.hitpos.vx;
    SetTarget(&bullet, side);
    gone = 0;
    for (int frame = 0; frame < 40 && !gone; frame++)
        Act(&bullet);
    assert(gone);
}

#define HEADSHOT MGS_MODERN_HEADSHOT

static int LifeAfter(unsigned options, int hx, int hy, int hz, int y, int z, int wall_x, int side, int speed)
{
    TARGET *guard;

    Reset(options);
    guard = Guard(0, 0, 0, hx, hy, hz);
    Fire(y, z, wall_x, side, speed);
    return guard->vital;
}

int main(void)
{
    static const int speeds[] = { 5000, 750, 2000 };

    for (int s = 0; s < 3; s++)
    {
        int v = speeds[s];

        /* Upright, neck at 1550: the head runs from 1493 to 1752. */
        assert(LifeAfter(HEADSHOT, 0, 1550, 0, 1650, 0, 0, PLAYER_SIDE, v) == 0);
        assert(LifeAfter(HEADSHOT, 0, 1550, 0, 1740, 0, 0, PLAYER_SIDE, v) == 0);
        assert(LifeAfter(HEADSHOT, 0, 1550, 0, 1650, 80, 0, PLAYER_SIDE, v) == 0);
        /* The collar, the shoulder and the air beside and above the head are not the head. */
        assert(LifeAfter(HEADSHOT, 0, 1550, 0, 1440, 0, 0, PLAYER_SIDE, v) == LIFE - 64);
        assert(LifeAfter(HEADSHOT, 0, 1550, 0, 1350, 0, 0, PLAYER_SIDE, v) == LIFE - 64);
        assert(LifeAfter(HEADSHOT, 0, 1550, 0, 1650, 200, 0, PLAYER_SIDE, v) == LIFE - 64);
        assert(LifeAfter(HEADSHOT, 0, 1550, 0, 1850, 0, 0, PLAYER_SIDE, v) == LIFE - 64);
        /* He leans or runs: the head is outside the body box, and still a head shot. */
        assert(LifeAfter(HEADSHOT, 0, 1550, 450, 1650, 450, 0, PLAYER_SIDE, v) == 0);
        assert(LifeAfter(HEADSHOT, 0, 1950, 0, 2080, 0, 0, PLAYER_SIDE, v) == 0);
        /* Beside that head the bullet flies on. */
        assert(LifeAfter(HEADSHOT, 0, 1550, 450, 1650, 650, 0, PLAYER_SIDE, v) == LIFE);
        /* A wall in front of the head stops it, the body box poking through or not. */
        assert(LifeAfter(HEADSHOT, -200, 1550, 0, 1650, 0, 200, PLAYER_SIDE, v) == LIFE - 64);
        assert(LifeAfter(HEADSHOT, 0, 1550, 450, 1650, 450, 400, PLAYER_SIDE, v) == LIFE);
        /* Off: the original damage, and nothing outside the box. */
        assert(LifeAfter(MGS_MODERN_ALL & ~HEADSHOT, 0, 1550, 0, 1650, 0, 0, PLAYER_SIDE, v) == LIFE - 64);
        assert(LifeAfter(0, 0, 1550, 450, 1650, 450, 0, PLAYER_SIDE, v) == LIFE);
        /* An enemy's own bullet never does it. */
        assert(LifeAfter(HEADSHOT, 0, 1550, 450, 1650, 450, 0, ENEMY_SIDE, v) == LIFE);
    }

    /* Two guards in line, the nearer one leaning into the shot: he dies, the other lives. */
    {
        TARGET *back, *front;

        Reset(HEADSHOT);
        back = Guard(0, 0, 0, 0, 1550, 0);
        front = Guard(1, 2000, -500, 2000, 1550, 0);
        Fire(1650, 0, 0, PLAYER_SIDE, 5000);
        assert(front->vital == 0 && back->vital == LIFE);
        /* The nearer body takes the bullet before a leaning head behind it. */
        Reset(HEADSHOT);
        back = Guard(0, 0, 0, 0, 1550, 450);
        front = Guard(1, 2000, 450, 2000, 1550, 250);
        Fire(1650, 450, 0, PLAYER_SIDE, 5000);
        assert(front->vital == LIFE - 64 && back->vital == LIFE);
        /* A guard on the floor or held by Snake is not hit outside his box. */
        Reset(HEADSHOT);
        back = Guard(0, 0, 0, 0, 1550, 450);
        back->side = PLAYER_SIDE;
        Fire(1650, 450, 0, PLAYER_SIDE, 5000);
        assert(back->vital == LIFE);
    }
    puts("mgs_vr_headshot_bullet_test: ok");
    return 0;
}
