/*
 * VR: Snake cannot walk through an enemy. Runs the game's own GM_ActControl and target table
 * (game/control.c, game/target.c) with the VR channel (mgs_vr.c): stick steps and the
 * room-scale jump stop at a guard's body or slide along it, free walking and the flat game are
 * unchanged, and the grab still works from the contact.
 */
#include "mgs_native.h"
#undef fprintf
#include <stdlib.h>
#include "../vendor/mgs/source/game/target.c"
#include "../vendor/mgs/source/game/control.c"
#include <assert.h>
#include <math.h>

#define FLOOR 1000
#define GUARD ( TARGET_AVAIL | TARGET_POWER | TARGET_CAPTURE | TARGET_PUSH | TARGET_TOUCH | TARGET_SEEK )
#define OCELOT ( TARGET_SEEK | TARGET_PUSH | TARGET_POWER )
#define LIQUID 0x17 /* no push class */

CONTROL *GM_PlayerControl;
int      GM_PlayerMap = 1, GM_PlayerStatus, GM_GameStatus;
SVECTOR  DG_ZeroVector;

/* An open floor: no walls, and a floor under every foot. */
int  HZD_OnlineHazardCheck(HZD_HDL *h, SVECTOR *a, SVECTOR *b, int f, int e) { (void)h; (void)a; (void)b; (void)f; (void)e; return 0; }
int  HZD_NearHazardCheck(HZD_HDL *h, SVECTOR *p, int r, int f, int e) { (void)h; (void)p; (void)r; (void)f; (void)e; return 0; }
int  HZD_LevelHazardCheck(HZD_HDL *h, SVECTOR *p, int f) { (void)h; (void)p; (void)f; return 1; }
void HZD_GetLevelHeight(int *levels) { levels[0] = FLOOR; levels[1] = 32000; }

/* Never reached on that floor, or of no account here. */
int   HZD_GetLevelAtr(void) { return 0; }
void  HZD_SetEvent(HZD_EVT *e, int n) { (void)e; (void)n; }
void  HZD_EnterTrap(HZD_HDL *h, HZD_EVT *e) { (void)h; (void)e; }
void *HZD_GetOnlineHazard(void) { return NULL; }
int   HZD_GetOnlineHazardAtr(void) { return 0; }
void  HZD_GetOnlineVector(SVECTOR *v) { (void)v; }
void  HZD_GetNearHazard(HZD_SEG **s) { (void)s; }
void  HZX_GetNearHazardAtr(char *a) { (void)a; }
void  HZD_GetNearVector(SVECTOR *v) { (void)v; }
int   HZD_HazardReaction(SVECTOR *v, int n, int r, SVECTOR *o) { (void)v; (void)n; (void)r; (void)o; return 1; }
void  GV_AddVec3(SVECTOR *a, SVECTOR *b, SVECTOR *o) { o->vx = a->vx + b->vx; o->vy = a->vy + b->vy; o->vz = a->vz + b->vz; }
void  GV_SubVec3(SVECTOR *a, SVECTOR *b, SVECTOR *o) { o->vx = a->vx - b->vx; o->vy = a->vy - b->vy; o->vz = a->vz - b->vz; }
int   GV_VecLen3(SVECTOR *v) { (void)v; return 0; }
void  GV_LenVec3(SVECTOR *a, SVECTOR *o, int l, int n) { (void)a; (void)o; (void)l; (void)n; }
int   GV_VecDir2(SVECTOR *v) { (void)v; return 0; }
void  GV_DirVec2(int d, int l, SVECTOR *v) { (void)d; (void)l; (void)v; }
void  GV_NearExp4PV(void *f, void *t, int n) { (void)f; (void)t; (void)n; }
void  GV_NearTimePV(void *f, void *t, int i, int n) { (void)f; (void)t; (void)i; (void)n; }
void  GV_ZeroMemory(void *p, int n) { memset(p, 0, n); }
int   GV_ReceiveMessage(int a, GV_MSG **m) { (void)a; (void)m; return 0; }
MAP  *GM_FindMap(int n) { (void)n; return NULL; }
MAP  *GM_GetMap(int n) { (void)n; return NULL; }
void  DG_SetPos2(SVECTOR *m, SVECTOR *r) { (void)m; (void)r; }
void  DG_MatrixRotYXZ(MATRIX *m, SVECTOR *v) { (void)m; (void)v; }
int   GCL_StrToSV(char *p, short *v) { (void)p; (void)v; return 0; }

static CONTROL snake;
static MAP     map;
static HZD_HDL hzd;

static void Reset(int x, int z)
{
    memset(&snake, 0, sizeof(snake));
    map.index = 1;
    map.hzd = &hzd;
    snake.map = &map;
    snake.r_sphere = 450;
    snake.height = 850;
    snake.hzd_height = -32767;
    snake.levels[0] = FLOOR;
    snake.mov.vx = x;
    snake.mov.vy = FLOOR + 850;
    snake.mov.vz = z;
    snake.skip_flag = CTRL_SKIP_TRAP | CTRL_SKIP_MESSAGE;
    GM_PlayerControl = &snake;
    GM_PlayerStatus = GM_GameStatus = 0;
    GM_CurrentMap = 1;
    GM_InitTargetSystem();
    MgsVrConfigure(1);
}

static TARGET *Body(int x, int z, int class, int size)
{
    SVECTOR  half = {size, 1500, size, 0}, centre = {x, FLOOR + 900, z, 0};
    TARGET  *target = GM_AllocTarget();

    GM_SetTarget(target, class, ENEMY_SIDE, &half);
    GM_MoveTarget(target, &centre);
    return target;
}

static void Walk(int dx, int dz, int frames)
{
    while (frames-- > 0)
    {
        snake.step.vx = dx;
        snake.step.vz = dz;
        GM_ActControl(&snake);
    }
}

static double Distance(const TARGET *target)
{
    return hypot(snake.mov.vx - target->center.vx, snake.mov.vz - target->center.vz);
}

static void Jump(int dx, int dz)
{
    MgsVrPose pose;

    memset(&pose, 0, sizeof(pose));
    pose.flags = MGS_VR_POSE_VALID;
    pose.forward[2] = 1.0f;
    pose.second_weapon = -1;
    pose.shift[0] = (float)dx;
    pose.shift[1] = (float)dz;
    MgsVrSetPose(&pose);
    Walk(0, 0, 20);
}

static void StopsAtEnemies(void)
{
    static const struct { int class, size; } enemies[] = {{GUARD, 300}, {OCELOT, 400}, {LIQUID, 200}};
    static const int ways[][2] = {{0, 60}, {60, 0}, {0, -60}, {-60, 0}, {42, 42}, {-42, 42}};
    unsigned enemy, way;

    for (enemy = 0; enemy < sizeof(enemies) / sizeof(*enemies); ++enemy)
        for (way = 0; way < sizeof(ways) / sizeof(*ways); ++way)
        {
            int     dx = ways[way][0], dz = ways[way][1];
            TARGET *target;

            /* The stick, straight at him, for five seconds: stops at the contact and stays. */
            Reset(-20 * dx, -20 * dz);
            target = Body(0, 0, enemies[enemy].class, enemies[enemy].size);
            Walk(dx, dz, 300);
            assert(Distance(target) >= 500.0 && Distance(target) < 503.0);
            assert(snake.mov.vx * dx + snake.mov.vz * dz < 0);
            /* Away from him at full speed. */
            {
                int x = snake.mov.vx, z = snake.mov.vz;

                Walk(-dx, -dz, 1);
                assert(snake.mov.vx == x - dx && snake.mov.vz == z - dz);
            }
            /* The player's own steps in the room, 1.2 m at once. */
            Reset(-12 * dx, -12 * dz);
            target = Body(0, 0, enemies[enemy].class, enemies[enemy].size);
            Jump(dx * 20, dz * 20);
            assert(Distance(target) >= 500.0 && Distance(target) < 503.0);
        }
}

static void SlidesAlong(void)
{
    TARGET *target;
    int     frame;

    /* Passing 40 cm beside his centre: around him, never inside, and out on the other side. */
    Reset(-400, -1200);
    target = Body(0, 0, GUARD, 300);
    for (frame = 0; frame < 60; ++frame)
    {
        Walk(0, 60, 1);
        assert(Distance(target) >= 500.0);
    }
    assert(snake.mov.vz > 1000 && snake.mov.vx < -400);

    /* Two guards shoulder to shoulder: no way between them. */
    Reset(0, -1200);
    target = Body(-350, 0, GUARD, 300);
    Body(350, 0, GUARD, 300);
    for (frame = 0; frame < 200; ++frame)
    {
        Walk(10, 60, 1);
        assert(Distance(target) >= 499.0 && hypot(snake.mov.vx - 350, snake.mov.vz) >= 499.0);
    }
    assert(snake.mov.vz < 0);
}

static void FreeWithoutEnemies(void)
{
    static const int classes[] = {TARGET_AVAIL, TARGET_AVAIL | TARGET_DOWN, TARGET_POWER | TARGET_SEEK};
    unsigned index;
    TARGET  *target;

    Reset(0, 0);
    Walk(37, -52, 10);
    assert(snake.mov.vx == 370 && snake.mov.vz == -520);
    Reset(0, 0);
    Jump(700, 0);
    assert(snake.mov.vx == 700 && snake.mov.vz == 0);
    /* A guard one step out of reach changes nothing. */
    Reset(0, 0);
    Body(560, 0, GUARD, 300);
    Walk(60, 0, 1);
    assert(snake.mov.vx == 60);
    /* Dead, knocked down, cameras and the like. */
    for (index = 0; index < sizeof(classes) / sizeof(*classes); ++index)
    {
        Reset(0, -1200);
        Body(0, 0, classes[index], 300);
        Walk(0, 60, 40);
        assert(snake.mov.vx == 0 && snake.mov.vz == 1200);
    }
    /* Mice, vehicles, allies, another storey, another map, a guard held by Snake. */
    for (index = 0; index < 6; ++index)
    {
        Reset(0, -1200);
        target = Body(0, 0, GUARD, index == 0 ? 70 : index == 1 ? 730 : 300);
        if (index == 2) target->flag |= TARGET_FLAG_ALLY;
        if (index == 3) target->center.vy += 2500;
        if (index == 4) target->map = 2;
        if (index == 5) target->side = PLAYER_SIDE;
        Walk(0, 60, 40);
        assert(snake.mov.vx == 0 && snake.mov.vz == 1200);
    }
    /* A dog in a crawlway does not shut Snake in; standing, he is stopped; a guard always stops. */
    for (index = 0; index < 3; ++index)
    {
        Reset(0, -1200);
        target = Body(0, 0, index == 2 ? GUARD : OCELOT, 500);
        GM_PlayerStatus = index ? PLAYER_GROUND : 0;
        Walk(0, 60, 40);
        assert(index == 1 ? snake.mov.vz == 1200 : Distance(target) < 503.0);
    }
    /* Scripted moves and the flat game: as in the original. */
    for (index = 0; index < 4; ++index)
    {
        Reset(0, -1200);
        Body(0, 0, GUARD, 300);
        if (index == 0) GM_GameStatus = STATE_DEMO;
        if (index == 1) GM_GameStatus = STATE_PADDEMO;
        if (index == 2) GM_PlayerStatus = PLAYER_PAD_OFF;
        if (index == 3) MgsVrConfigure(0);
        Walk(0, 60, 40);
        assert(snake.mov.vx == 0 && snake.mov.vz == 1200);
    }
}

static void EnemyCloserThanTheGap(void)
{
    TARGET *target;
    int     frame;

    /* He walked into Snake: no deeper, not even a little each frame, and out at full speed. */
    Reset(0, -220);
    target = Body(30, 0, GUARD, 300);
    for (frame = 0; frame < 300; ++frame)
    {
        Walk(frame % 7 - 3, 60, 1);
        assert(Distance(target) >= 222.0);
    }
    Reset(0, -220);
    Body(0, 0, GUARD, 300);
    Walk(0, -60, 1);
    assert(snake.mov.vz == -280);
}

static void GrabFromTheContact(void)
{
    /* chara/snake/sna_init.c sna_vr_choke_target: 400 ahead of Snake, 600 each way. */
    SVECTOR size = {600, 600, 600, 0}, ahead;
    TARGET  arms, *guard;

    Reset(0, -1200);
    guard = Body(0, 0, GUARD, 300);
    Walk(0, 60, 60);
    assert(Distance(guard) < 503.0);
    memset(&arms, 0, sizeof(arms));
    GM_SetTarget(&arms, TARGET_CAPTURE, PLAYER_SIDE, &size);
    ahead = snake.mov;
    ahead.vz += 400;
    GM_MoveTarget(&arms, &ahead);
    assert(GM_CaptureTarget(&arms) == guard && guard->captured);
    /* Snake closes in on him before the guard's own actor has answered, and while he holds him. */
    Walk(0, 50, 4);
    assert(snake.mov.vz == -300);
    guard->damaged = 0;
    guard->side = PLAYER_SIDE;
    Walk(0, 50, 4);
    assert(snake.mov.vz == -100);
    /* Let go while still against him: free to step back. */
    guard->side = ENEMY_SIDE;
    Walk(0, -60, 1);
    assert(snake.mov.vz == -160);
    /* Touch: the guard still notices Snake at the contact (both touch boxes 300). */
    {
        TARGET  touch;
        SVECTOR half = {300, 800, 300, 0};

        Reset(0, -1200);
        guard = Body(0, 0, GUARD, 300);
        Walk(0, 60, 60);
        memset(&touch, 0, sizeof(touch));
        GM_SetTarget(&touch, TARGET_TOUCH, PLAYER_SIDE, &half);
        GM_MoveTarget(&touch, &snake.mov);
        assert(GM_TouchTarget(&touch));
    }
}

int main(void)
{
    StopsAtEnemies();
    SlidesAlong();
    FreeWithoutEnemies();
    EnemyCloserThanTheGap();
    GrabFromTheContact();
    return 0;
}
