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
static MATRIX  head; /* the guard's head part: 1600 up, on his axis */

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
    SVECTOR entry = { 300, 0, 0 }, step = { -5000, 0, 0 };

    entry.vy = (short)y;
    GM_SetTarget(&bullet, TARGET_POWER, side, &bullet_size);
    GM_SetPowerTarget(&bullet, POWER_ONCE, 1, SOCOM, 0, &no_force);
    GM_MoveTarget(&bullet, &entry);
    GM_SetHeadshotBullet(marked ? &bullet : NULL, &step);
    GM_PowerTarget(&bullet);
    GM_SetHeadshotBullet(NULL, NULL);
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
        GM_SetHeadTarget(guard, &head);
    life = ShootAs(guard, y, bullet_side, marked);
    GM_FreeTarget(guard);
    return life;
}

static int ShotOnce(unsigned features, int y, int player, int side, int with_head)
{
    return ShotOnceAs(features, y, player ? PLAYER_SIDE : ENEMY_SIDE, player, side, with_head);
}

static void TestLine(void)
{
    int from[3] = { 300, 1600, 0 }, along[3] = { -5000, 0, 0 }, at[3] = { 0, 1600, 0 };
    int high[3] = { 0, 1900, 0 }, edge[3] = { 0, 1600 + MGS_HEADSHOT_RADIUS, 0 };
    int behind[3] = { 900, 1600, 0 }, zero[3] = { 0, 0, 0 }, slant[3] = { -5000, -1000, 0 };
    int low_head[3] = { 0, 1540, 0 };

    assert(MgsHeadshotLineHitsHead(from, along, at, MGS_HEADSHOT_RADIUS));
    assert(MgsHeadshotLineHitsHead(from, along, edge, MGS_HEADSHOT_RADIUS));
    assert(!MgsHeadshotLineHitsHead(from, along, high, MGS_HEADSHOT_RADIUS));
    assert(!MgsHeadshotLineHitsHead(from, along, behind, MGS_HEADSHOT_RADIUS));
    assert(!MgsHeadshotLineHitsHead(from, zero, at, MGS_HEADSHOT_RADIUS));
    /* A downward shot still meets a head just below its entry height. */
    assert(MgsHeadshotLineHitsHead(from, slant, low_head, MGS_HEADSHOT_RADIUS));
    /* Map coordinates far apart do not overflow the test. */
    {
        int far_from[3] = { -30000, 1600, -30000 }, far_dir[3] = { 5000, 0, 5000 };
        int far_head[3] = { 30000, 1600, 30000 }, far_miss[3] = { 30000, 1600, -30000 };
        assert(MgsHeadshotLineHitsHead(far_from, far_dir, far_head, MGS_HEADSHOT_RADIUS));
        assert(!MgsHeadshotLineHitsHead(far_from, far_dir, far_miss, MGS_HEADSHOT_RADIUS));
    }
}

static void TestLethalRule(void)
{
    assert(MgsHeadshotLethal(1, 1, 1, 1));
    assert(!MgsHeadshotLethal(0, 1, 1, 1));
    assert(!MgsHeadshotLethal(1, 0, 1, 1));
    assert(!MgsHeadshotLethal(1, 1, 0, 1));
    assert(!MgsHeadshotLethal(1, 1, 1, 0));
}

static void TestTargets(void)
{
    head.t[0] = 0;
    head.t[1] = 1600;
    head.t[2] = 0;

    /* Off: the original damage, head or body. */
    assert(ShotOnce(0, 1600, 1, ENEMY_SIDE, 1) == LIFE - SOCOM);
    /* Other Modern features on, head shot off: still original. */
    assert(ShotOnce(MGS_MODERN_ALL & ~MGS_MODERN_HEADSHOT, 1600, 1, ENEMY_SIDE, 1) == LIFE - SOCOM);
    /* On: one bullet through the head kills. */
    assert(ShotOnce(MGS_MODERN_HEADSHOT, 1600, 1, ENEMY_SIDE, 1) == 0);
    assert(ShotOnce(MGS_MODERN_ALL, 1600, 1, ENEMY_SIDE, 1) == 0);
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
        GM_SetHeadTarget(guard, &head);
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
        GM_SetHeadTarget(guard, &head);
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
        GM_SetHeadTarget(guard, &head);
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
    GM_SetHeadTarget(guard, &head);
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
    TestLine();
    TestLethalRule();
    TestTargets();
    TestLauncherSwitch();
    puts("mgs_vr_headshot_test: ok");
    return 0;
}
