/*
 * Modern VR Experience, "Head shot (enemies only)": runs the game's own target table
 * (game/target.c) with mgs_vr_headshot.c and mgs_vr_experience.c. A player bullet through a
 * guard's head part takes all his life; body shots, enemy bullets, the player's own body,
 * Nostalgic mode and the feature switched off keep the original damage.
 */
#include "mgs_native.h"
#undef fprintf
#include <stdlib.h>
#include "../vendor/mgs/source/game/target.c"
#include <assert.h>
#include <stdio.h>

#define GUARD ( TARGET_AVAIL | TARGET_POWER | TARGET_CAPTURE | TARGET_PUSH | TARGET_TOUCH | TARGET_SEEK )
#define LIFE 1024
#define SOCOM 64

int     GM_PlayerMap = 1, GM_CurrentMap = 1;
SVECTOR DG_ZeroVector;

void GV_AddVec3(SVECTOR *a, SVECTOR *b, SVECTOR *o) { o->vx = a->vx + b->vx; o->vy = a->vy + b->vy; o->vz = a->vz + b->vz; }
void GV_SubVec3(SVECTOR *a, SVECTOR *b, SVECTOR *o) { o->vx = a->vx - b->vx; o->vy = a->vy - b->vy; o->vz = a->vz - b->vz; }
int  GV_VecDir2(SVECTOR *v) { (void)v; return 0; }
void GV_DirVec2(int d, int l, SVECTOR *v) { (void)d; (void)l; (void)v; }

static SVECTOR guard_size = { 300, 1000, 300 };
static SVECTOR bullet_size = { 10, 10, 10 };
static SVECTOR no_force;
/* The guard's head part, on his axis: the bounds of the real model (ippanhei, s01a). */
static DG_MDL  head_model = { 0, 0, -85, -57, -84, 85, 202, 99 };
static DG_OBJ  head;

static TARGET *Guard(int side)
{
    TARGET *t = GM_AllocTarget();
    SVECTOR at = { 0, 1000, 0 };

    GM_SetTarget(t, GUARD, side, &guard_size);
    GM_SetPowerTarget(t, POWER_DECREASE, -1, LIFE, 10, &no_force);
    GM_MoveTarget(t, &at);
    return t;
}

/* Fires one bullet that enters the guard's box at `y` on its +x face, travelling along -x,
 * the way okajima/bullet.c resolves a hit. Returns the guard's life afterwards. */
static int ShootAs(TARGET *guard, int y, int side, int marked)
{
    TARGET  bullet;
    SVECTOR entry = { 300, 0, 0 };
    int     from[3] = { 2000, y, 0 }, to[3] = { -3000, y, 0 };

    entry.vy = (short)y;
    GM_SetTarget(&bullet, TARGET_POWER, side, &bullet_size);
    GM_SetPowerTarget(&bullet, POWER_ONCE, 1, SOCOM, 0, &no_force);
    GM_MoveTarget(&bullet, &entry);
    GM_SetHeadshotBullet(marked ? &bullet : NULL, from, to);
    GM_PowerTarget(&bullet);
    GM_SetHeadshotBullet(NULL, NULL, NULL);
    return guard->vital;
}

/* A player bullet, marked as okajima/bullet.c marks it. */
static int Shoot(TARGET *guard, int y, int player)
{
    return ShootAs(guard, y, player ? PLAYER_SIDE : ENEMY_SIDE, player);
}

static int ShotOnceAs(unsigned features, int y, int bullet_side, int marked, int side, int with_head)
{
    TARGET *guard;
    int     life;

    GM_InitTargetSystem();
    MgsVrExperienceConfigure(features);
    guard = Guard(side);
    if (with_head)
        GM_SetHeadTarget(guard, &head.world);
    life = ShootAs(guard, y, bullet_side, marked);
    GM_FreeTarget(guard);
    return life;
}

static int ShotOnce(unsigned features, int y, int player, int side, int with_head)
{
    return ShotOnceAs(features, y, player ? PLAYER_SIDE : ENEMY_SIDE, player, side, with_head);
}

/* The head's box, for every kind of guard model in the game (lo, hi from the discs). */
static const int bounds[][6] = {
    { -85, -57, -84, 85, 202, 99 },   { -72, -40, -90, 80, 207, 99 },  { -74, -60, -79, 74, 169, 80 },
    { -94, -36, -84, 94, 188, 145 },  { -73, -46, -93, 73, 173, 123 }, { -88, -63, -59, 88, 170, 175 },
};

static int Along(const short m[3][3], const int *t, const int *b, int x, int y, int z, int axis, double *at)
{
    /* A 4 m shot through the point (x, y, z) of the head, along one of the head's own axes. */
    int from[3], to[3], i;

    for (i = 0; i < 3; i++)
    {
        double p = t[i] + (m[i][0] * (double)x + m[i][1] * (double)y + m[i][2] * (double)z) / 4096.0;

        from[i] = (int)(p + m[i][axis] * 2000.0 / 4096.0);
        to[i] = (int)(p - m[i][axis] * 2000.0 / 4096.0);
    }
    return MgsHeadshotSegmentHitsBox(from, to, m, t, b, b + 3, at);
}

static void TestBox(void)
{
    /* Upright; turned 90 degrees; bowed 45 degrees; all of it at the far end of a big map. */
    static const short upright[3][3] = { { 4096, 0, 0 }, { 0, 4096, 0 }, { 0, 0, 4096 } };
    static const short turned[3][3] = { { 0, 0, 4096 }, { 0, 4096, 0 }, { -4096, 0, 0 } };
    static const short bowed[3][3] = { { 4096, 0, 0 }, { 0, 2896, -2896 }, { 0, 2896, 2896 } };
    static const int   places[][3] = { { 0, 1550, 0 }, { -30000, 1550, 30000 } };
    double             at;

    for (unsigned b = 0; b < sizeof bounds / sizeof bounds[0]; b++)
        for (int turn = 0; turn < 3; turn++)
            for (int place = 0; place < 2; place++)
            {
                const short(*m)[3] = turn == 0 ? upright : turn == 1 ? turned : bowed;
                const int *t = places[place], *box = bounds[b];
                int        margin = MGS_HEADSHOT_MARGIN + 3, y = (box[1] + box[4]) / 2;

                for (int axis = 0; axis < 3; axis += 2)
                {
                    int width = axis == 0 ? 2 : 0; /* the head's axis across the shot */

                    /* Through the middle, just inside every edge, just outside. */
                    assert(Along(m, t, box, 0, y, 0, axis, &at) && at > 0.4 && at < 0.5);
                    assert(Along(m, t, box, 0, box[1] + 5, 0, axis, NULL));
                    assert(Along(m, t, box, 0, box[4] - 5, 0, axis, NULL));
                    assert(!Along(m, t, box, 0, box[1] - 5, 0, axis, NULL));
                    assert(!Along(m, t, box, 0, box[4] + margin, 0, axis, NULL));
                    for (int side = 0; side < 2; side++)
                    {
                        int edge = box[width + 3 * side], out = side ? margin : -margin, in = side ? -5 : 5;

                        assert(Along(m, t, box, width ? 0 : edge + in, y, width ? edge + in : 0, axis, NULL));
                        assert(!Along(m, t, box, width ? 0 : edge + out, y, width ? edge + out : 0, axis, NULL));
                    }
                }
            }
    {
        const int *b = bounds[0], t[3] = { 0, 1550, 0 }, empty[3] = { 0, 0, 0 };
        int        from[3] = { 2000, 1650, 0 }, to[3] = { 300, 1650, 0 }, past[3] = { -300, 1650, 0 };
        short      none[3][3] = { { 0 } };

        /* Stopped before it, starting behind it, starting inside it, not moving. */
        assert(!MgsHeadshotSegmentHitsBox(from, to, upright, t, b, b + 3, NULL));
        assert(!MgsHeadshotSegmentHitsBox(past, (int[3]){ -2000, 1650, 0 }, upright, t, b, b + 3, NULL));
        assert(MgsHeadshotSegmentHitsBox((int[3]){ 0, 1600, 0 }, from, upright, t, b, b + 3, &at) && at == 0.0);
        assert(!MgsHeadshotSegmentHitsBox(from, from, upright, t, b, b + 3, NULL));
        /* No model bounds or no pose yet: never hit. */
        assert(!MgsHeadshotSegmentHitsBox(from, past, upright, t, empty, empty, NULL));
        assert(!MgsHeadshotSegmentHitsBox(from, past, none, t, b, b + 3, NULL));
    }
}

static void TestLethalRule(void)
{
    assert(MgsHeadshotLethal(1, 1, 1, 1));
    assert(!MgsHeadshotLethal(0, 1, 1, 1));
    assert(!MgsHeadshotLethal(1, 0, 1, 1));
    assert(!MgsHeadshotLethal(1, 1, 0, 1));
    assert(!MgsHeadshotLethal(1, 1, 1, 0));
    /* Ten pictures sent, two unanswered: the eighth was just taken, the seventh was on view. */
    assert(MgsHeadshotSeenPicture(10, 2) == 7);
    assert(MgsHeadshotSeenPicture(1, 0) == 0 && MgsHeadshotSeenPicture(0, 0) == 0 && MgsHeadshotSeenPicture(3, 5) == 0);
}

static void TestTargets(void)
{
    head.world.m[0][0] = head.world.m[1][1] = head.world.m[2][2] = 4096;
    head.world.t[1] = 1550;
    head.model = &head_model;

    /* Off: the original damage, head or body. */
    assert(ShotOnce(0, 1600, 1, ENEMY_SIDE, 1) == LIFE - SOCOM);
    /* Other Modern features on, head shot off: still original. */
    assert(ShotOnce(MGS_MODERN_ALL & ~MGS_MODERN_HEADSHOT, 1600, 1, ENEMY_SIDE, 1) == LIFE - SOCOM);
    /* On: one bullet through the head kills. */
    assert(ShotOnce(MGS_MODERN_HEADSHOT, 1600, 1, ENEMY_SIDE, 1) == 0);
    assert(ShotOnce(MGS_MODERN_ALL, 1600, 1, ENEMY_SIDE, 1) == 0);
    /* The top of the head is the head; the collar, just below the chin, is not. */
    assert(ShotOnce(MGS_MODERN_HEADSHOT, 1740, 1, ENEMY_SIDE, 1) == 0);
    assert(ShotOnce(MGS_MODERN_HEADSHOT, 1440, 1, ENEMY_SIDE, 1) == LIFE - SOCOM);
    assert(ShotOnce(MGS_MODERN_HEADSHOT, 1335, 1, ENEMY_SIDE, 1) == LIFE - SOCOM);
    /* On, body shot: original damage. */
    assert(ShotOnce(MGS_MODERN_HEADSHOT, 800, 1, ENEMY_SIDE, 1) == LIFE - SOCOM);
    /* On, a target without a head part (bosses, cameras, objects): original damage. */
    assert(ShotOnce(MGS_MODERN_HEADSHOT, 1600, 1, ENEMY_SIDE, 0) == LIFE - SOCOM);
    /* On, an enemy bullet through the head of a player-side body (Snake): original damage. */
    assert(ShotOnce(MGS_MODERN_HEADSHOT, 1600, 0, PLAYER_SIDE, 1) == LIFE - SOCOM);
    /* On, another player-side power target that is not a bullet (a punch, a blast): original. */
    assert(ShotOnceAs(MGS_MODERN_HEADSHOT, 1600, PLAYER_SIDE, 0, ENEMY_SIDE, 1) == LIFE - SOCOM);

    /* The damage taken is the whole life, as the guard's death check (vital <= 0) expects. */
    {
        TARGET *guard;

        GM_InitTargetSystem();
        MgsVrExperienceConfigure(MGS_MODERN_HEADSHOT);
        guard = Guard(ENEMY_SIDE);
        GM_SetHeadTarget(guard, &head.world);
        assert(Shoot(guard, 1600, 1) == 0);
        assert(guard->damage == LIFE);
        assert(guard->damaged & TARGET_POWER);
        GM_FreeTarget(guard);
    }

    /* A freed slot forgets its head: the next target there is an ordinary one. */
    {
        TARGET *guard, *next;

        GM_InitTargetSystem();
        MgsVrExperienceConfigure(MGS_MODERN_HEADSHOT);
        guard = Guard(ENEMY_SIDE);
        GM_SetHeadTarget(guard, &head.world);
        GM_FreeTarget(guard);
        next = Guard(ENEMY_SIDE);
        assert(next == guard);
        assert(Shoot(next, 1600, 1) == LIFE - SOCOM);
        GM_FreeTarget(next);
    }

    /* A new stage forgets every head. */
    {
        TARGET *guard;

        GM_InitTargetSystem();
        MgsVrExperienceConfigure(MGS_MODERN_HEADSHOT);
        guard = Guard(ENEMY_SIDE);
        GM_SetHeadTarget(guard, &head.world);
        GM_InitTargetSystem();
        guard = Guard(ENEMY_SIDE);
        assert(Shoot(guard, 1600, 1) == LIFE - SOCOM);
    }
}

static void SetEnvironment(const char *name, const char *value)
{
#ifdef _WIN32
    _putenv_s(name, value ? value : "");
#else
    if (value)
        setenv(name, value, 1);
    else
        unsetenv(name);
#endif
}

static int EnvironmentShot(const char *mode, const char *headshot)
{
    TARGET *guard;
    int     life;

    SetEnvironment("MGS_VR_EXPERIENCE", mode);
    SetEnvironment("MGS_MODERN_HEADSHOT", headshot);
    MgsVrExperienceLoad();
    GM_InitTargetSystem();
    guard = Guard(ENEMY_SIDE);
    GM_SetHeadTarget(guard, &head.world);
    life = Shoot(guard, 1600, 1);
    GM_FreeTarget(guard);
    return life;
}

static void TestLauncherSwitch(void)
{
    /* Modern with the head shot box ticked: on. */
    assert(EnvironmentShot("modern", "1") == 0);
    /* Nostalgic keeps the original game even if the sub-option was left ticked. */
    assert(EnvironmentShot("nostalgic", "1") == LIFE - SOCOM);
    /* Modern with the box unticked, absent or not exactly "1": off. */
    assert(EnvironmentShot("modern", "0") == LIFE - SOCOM);
    assert(EnvironmentShot("modern", NULL) == LIFE - SOCOM);
    assert(EnvironmentShot("modern", "true") == LIFE - SOCOM);
    assert(EnvironmentShot("modern", "11") == LIFE - SOCOM);
    /* No mode at all (older launcher): off. */
    assert(EnvironmentShot(NULL, "1") == LIFE - SOCOM);
}

int main(void)
{
    TestBox();
    TestLethalRule();
    TestTargets();
    TestLauncherSwitch();
    puts("mgs_vr_headshot_test: ok");
    return 0;
}
