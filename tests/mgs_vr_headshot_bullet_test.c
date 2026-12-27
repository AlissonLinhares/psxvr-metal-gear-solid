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
#include <math.h>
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

/* A point of the box, `u` `v` `w` from its low corner (0) to its high one (1). */
static void Point(const int c[24], double u, double v, double w, int out[3])
{
    for (int i = 0; i < 3; i++)
        out[i] = (int)floor(c[i] + u * (c[3 + i] - c[i]) + v * (c[6 + i] - c[i]) + w * (c[12 + i] - c[i]) + 0.5);
}

/*
 * The red boxes of the headset (GM_HeadshotBoxes, Alisson 2026-12-26: "I want to confirm it by
 * eye") are the collider itself: a shot through the drawn box, just inside each of its faces,
 * hits the head and one just outside does not, however the head is turned.
 */
static void DrawnBoxIsTheCollider(void)
{
    static const double rolls[][3] = { { 0, 0, 0 }, { 0, 1.1, 0 }, { 0.5, -2.3, 0.2 }, { -0.9, 0.7, 1.4 }, { 1.5, 3.0, -0.6 } };
    int boxes[4][24];

    for (int r = 0; r < 5; r++)
    {
        TARGET *guard;
        double  x = rolls[r][0], y = rolls[r][1], z = rolls[r][2];
        double  m[3][3] = {
            { cos(y) * cos(z) + sin(y) * sin(x) * sin(z), -cos(y) * sin(z) + sin(y) * sin(x) * cos(z), sin(y) * cos(x) },
            { cos(x) * sin(z), cos(x) * cos(z), -sin(x) },
            { -sin(y) * cos(z) + cos(y) * sin(x) * sin(z), sin(y) * sin(z) + cos(y) * sin(x) * cos(z), cos(y) * cos(x) } };

        Reset(HEADSHOT);
        guard = Guard(0, 0, 0, 120, 1550, -300);
        for (int i = 0; i < 9; i++)
            heads[0].world.m[i / 3][i % 3] = (short)floor(m[i / 3][i % 3] * 4096 + 0.5);
        assert(GM_HeadshotBoxes(boxes, 4) == 1);
        for (int axis = 0; axis < 3; axis++)
            for (int side = 0; side < 2; side++)
                for (int out = 0; out < 2; out++)
                    for (int across = 1; across < 3; across++)
                    {
                        /* A line parallel to the face, 1 % (about 3 mm) inside or outside it. */
                        double a[3] = { 0.5, 0.5, 0.5 }, b[3];
                        int    from[3], to[3];

                        a[axis] = side ? (out ? 1.015 : 0.985) : (out ? -0.015 : 0.015);
                        memcpy(b, a, sizeof(b));
                        a[(axis + across) % 3] = -3;
                        b[(axis + across) % 3] = 4;
                        Point(boxes[0], a[0], a[1], a[2], from);
                        Point(boxes[0], b[0], b[1], b[2], to);
                        assert(SegmentHitsHead(guard, from, to, NULL) == !out);
                    }
        /* It follows the head part, with no memory of where it was. */
        {
            int moved[4][24];

            heads[0].world.t[0] += 77;
            heads[0].world.t[1] -= 400;
            assert(GM_HeadshotBoxes(moved, 4) == 1);
            for (int i = 0; i < 24; i++)
                assert(moved[0][i] == boxes[0][i] + (i % 3 == 0 ? 77 : i % 3 == 1 ? -400 : 0));
        }
    }
    /* Upright: the sizes of the model, 30 more on every side but the chin. */
    Reset(HEADSHOT);
    Guard(0, 0, 0, 0, 1550, 0);
    assert(GM_HeadshotBoxes(boxes, 4) == 1);
    assert(boxes[0][0] == -115 && boxes[0][1] == 1550 - 57 && boxes[0][2] == -114);
    assert(boxes[0][21] == 115 && boxes[0][22] == 1550 + 232 && boxes[0][23] == 129);
    /* One box per guard a bullet looks for, no more than there is room for. */
    Guard(1, 2000, 0, 2000, 1550, 0);
    assert(GM_HeadshotBoxes(boxes, 4) == 2 && GM_HeadshotBoxes(boxes, 1) == 1);
    /* None: the option off, a guard held by Snake, one that cannot be hit, one of another map. */
    MgsVrExperienceConfigure(MGS_MODERN_ALL & ~HEADSHOT);
    assert(GM_HeadshotBoxes(boxes, 4) == 0);
    MgsVrExperienceConfigure(HEADSHOT);
    GM_TargetDatas[0].side = PLAYER_SIDE;
    assert(GM_HeadshotBoxes(boxes, 4) == 1);
    GM_TargetDatas[1].class = TARGET_AVAIL;
    assert(GM_HeadshotBoxes(boxes, 4) == 0);
    GM_TargetDatas[1].class = GUARD;
    GM_TargetDatas[1].map = 2;
    assert(GM_HeadshotBoxes(boxes, 4) == 0);
}

/*
 * A guard on the move (Alisson 2026-12-26: "sometimes I shoot a walking guard in the head and it
 * does not count"). Frame by frame as the game runs: every frame he steps, the bullet looks for
 * him, and the heads go into the next picture. The player shoots at the picture `late` frames old,
 * `off` beside the middle of the head in it, from `far` away. Returns the life left.
 */
static int MovingGuard(unsigned options, int step_x, int step_z, int late, int far, int off, int side)
{
    enum { FIRST = 40 }; /* frame of the trigger; the store has gone round by then */
    Work    bullet;
    TARGET *guard;
    int     aimed = FIRST - late, flying = 0;

    Reset(options);
    guard = Guard(0, 0, 0, 0, 1550, 0);
    memset(&bullet, 0, sizeof(bullet));
    gone = 0;
    for (int frame = 1; frame < FIRST + 30 && !gone; frame++)
    {
        SVECTOR at = { step_x * (frame - FIRST), 1000, step_z * (frame - FIRST) };

        GM_MoveTarget(guard, &at);
        if (flying)
            Act(&bullet);
        heads[0].world.t[0] = at.vx;
        heads[0].world.t[2] = at.vz;
        GM_RememberHeads(frame);
        if (frame == FIRST)
        {
            GM_SetSeenHeads(aimed);
            bullet.map = 1;
            bullet.side = side;
            bullet.damage = 64;
            bullet.length = 100000;
            bullet.speed = 5000;
            bullet.step.vx = -5000;
            bullet.pos.vx = far;
            bullet.pos.vy = 1650;
            bullet.pos.vz = step_z * (aimed - FIRST) + off;
            bullet.hitpos = bullet.pos;
            bullet.hitpos.vx = -30000;
            bullet.hit_dist = far + 30000;
            bullet.picture = side == PLAYER_SIDE ? GM_SeenHeads() : 0;
            SetTarget(&bullet, side);
            flying = 1;
        }
    }
    GM_SetSeenHeads(0);
    GM_SetHeadshotPicture(0);
    return guard->vital;
}

static void MovingGuards(void)
{
    static const int fars[] = { 1500, 3000, 7000, 12000, 17000, 22000 };

    for (int f = 0; f < 6; f++)
        for (int late = 1; late <= 4; late++)
            for (int speed = -100; speed <= 100; speed += 50)
            {
                /* Across, and straight towards or away: the head he saw is the head he hits. */
                for (int off = -100; off <= 100; off += 50)
                {
                    assert(MovingGuard(HEADSHOT, 0, speed, late, fars[f], off, PLAYER_SIDE) == 0);
                    assert(MovingGuard(HEADSHOT, speed, 0, late, fars[f], off, PLAYER_SIDE) == 0);
                }
                /* No bigger than before: beside the head in the picture is no head shot, even where
                 * the head is by now. */
                for (int off = -400; off <= 400; off += 50)
                    if (off < -120 || off > 135)
                        assert(MovingGuard(HEADSHOT, 0, speed, late, fars[f], off, PLAYER_SIDE) > 0);
                /* Off, or not the player's: the original. */
                assert(MovingGuard(MGS_MODERN_ALL & ~HEADSHOT, 0, speed, late, fars[f], 0, PLAYER_SIDE) >= LIFE - 64);
                assert(MovingGuard(HEADSHOT, 0, speed, late, fars[f], 0, ENEMY_SIDE) == LIFE);
            }
    /* Another guard in the slot of one who left is not hit where that one's head was. */
    {
        TARGET *guard;
        int     from[3] = { 5000, 1650, 0 }, to[3] = { -5000, 1650, 0 };

        Reset(HEADSHOT);
        guard = Guard(0, 0, 0, 0, 1550, 0);
        GM_RememberHeads(5);
        GM_SetHeadshotPicture(5);
        heads[0].world.t[2] = 900;
        assert(SegmentHitsHead(guard, from, to, NULL));
        /* A picture no longer kept, or none: where he is. */
        GM_SetHeadshotPicture(4);
        assert(!SegmentHitsHead(guard, from, to, NULL));
        GM_SetHeadshotPicture(0);
        assert(!SegmentHitsHead(guard, from, to, NULL));
        GM_SetHeadshotPicture(5);
        GM_FreeTarget(guard);
        assert(Guard(1, 0, 900, 0, 1550, 900) == guard);
        assert(!SegmentHitsHead(guard, from, to, NULL));
        GM_SetHeadshotPicture(0);
    }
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
    DrawnBoxIsTheCollider();
    MovingGuards();
    puts("mgs_vr_headshot_bullet_test: ok");
    return 0;
}
