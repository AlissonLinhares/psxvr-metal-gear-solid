/*
 * Modern VR long sight on the cinema screen, with each soldier's and camera's own eyes (one
 * executable per source file, SIGHT_*). Alisson 2026-12-24: during a scene in play the guards saw
 * Snake from afar and killed him. His log (heliport s01a): pad taken by the script, a guard with
 * 5000 of sight saw him from 24.8 m, alarm, game over before the scene ended.
 */
#include "mgs_native.h"
#if defined(SIGHT_ENEMY)
#include "../vendor/mgs/source/enemy/enemy.c"
#elif defined(SIGHT_ZAKO11A)
#include "../vendor/mgs/source/animal/zako11a/zk11aact.c"
#elif defined(SIGHT_ZAKO11E)
#include "../vendor/mgs/source/animal/zako11e/zk11eenemy.c"
#elif defined(SIGHT_ZAKO11F)
#include "../vendor/mgs/source/animal/zako11f/zk11fact.c"
#elif defined(SIGHT_S10)
#include "../vendor/mgs/source/overlays/s10a/animal/zako10/zk10act.c"
#elif defined(SIGHT_S14)
#include "../vendor/mgs/source/overlays/s14e/animal/zako14/zk11aact.c"
#elif defined(SIGHT_S19)
#include "../vendor/mgs/source/overlays/s19a/guard/sensing.c"
#elif defined(SIGHT_CAMERA)
#include "../vendor/mgs/source/enemy/camera.c"
#elif defined(SIGHT_CAMERA2)
#include "../vendor/mgs/source/enemy/camera2.c"
#elif defined(SIGHT_GUNCAME)
#include "../vendor/mgs/source/okajima/guncame.c"
#endif
#undef printf
#undef fprintf
#include "mgs_enemy_range.h"
#include "mgs_vr_experience.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

/* The world: open ground, Snake straight ahead along x. */
int      GM_PlayerMap = 1, GM_PlayerStatus, GV_Time;
SVECTOR  GM_PlayerPosition;
CONTROL *GM_WhereList[96];
void GV_SubVec3(SVECTOR *a, SVECTOR *b, SVECTOR *out)
{
    out->vx = a->vx - b->vx;
    out->vy = a->vy - b->vy;
    out->vz = a->vz - b->vz;
}
int GV_VecLen3(SVECTOR *v) { return v->vx < 0 ? -v->vx : v->vx; }
int GV_DiffVec3(SVECTOR *a, SVECTOR *b) { return a->vx > b->vx ? a->vx - b->vx : b->vx - a->vx; }
int GV_VecDir2(SVECTOR *v) { return 0; }
int GV_DiffDirAbs(int a, int b) { return 0; }
int HZD_OnlineHazardCheck(HZD_HDL *hzd, SVECTOR *from, SVECTOR *to, int flag, int attribute) { return 0; }
int GM_OnlineTargetCheckAny(SVECTOR *from, SVECTOR *to, int map, SVECTOR *hit) { return 0; }
int GM_ItemIsOn(int item) { return 0; }
int MgsVrEnabled(void) { return 1; }

static MAP     map;
static HZD_HDL hzd;
static TARGET  target;

#if defined(SIGHT_CAMERA) || defined(SIGHT_CAMERA2) || defined(SIGHT_GUNCAME)
#define ORIGINAL 6000
#define SCALE MGS_ENEMY_RANGE_SCALE

static Work eye;
#if defined(SIGHT_CAMERA2)
int GM_AlertMode, GM_AlertLevel;
typedef struct { DG_OBJS objs; DG_OBJ obj[2]; } OBJS_HEAD;
void GM_SeSet(SVECTOR *pos, int sound) {}
void COM_CallBikkuriSe(SVECTOR *pos, int sound) {}
void AN_HeadMark(MATRIX *world, int type) {}
static POLY_FT4 led[2];
static DG_PRIM  led_prim;
static OBJS_HEAD head;
#endif

/* The camera looks for a frame: does it see Snake? */
static int Sees(int distance)
{
    memset(&eye, 0, sizeof(eye));
    map.index = 1;
    map.hzd = &hzd;
    eye.control.map = &map;
    GM_WhereList[0] = &eye.control;
    GM_PlayerPosition.vx = distance;
#if defined(SIGHT_CAMERA)
    eye.field_280 = 512;
    eye.field_27E = ORIGINAL;
    return s01a_camera_800D4E08(&eye);
#elif defined(SIGHT_CAMERA2)
    eye.width = 512;
    eye.length = ORIGINAL;
    return CheckVisible(&eye);
#else
    eye.field_408 = 1;
    eye.field_368 = 512;
    eye.field_364 = ORIGINAL;
    for (int i = 0; i < 3; i++)
        eye.field_3AC[i] = GM_PlayerPosition;
    return GunCame_800C7224(&eye);
#endif
}

#if defined(SIGHT_CAMERA2)
static char *stage = "s19a";
char *GM_GetArea(int flag) { return stage; }

/* The camera Sees() set up, for two seconds. */
static void Look(void)
{
    led_prim.packs[0] = &led[0];
    led_prim.packs[1] = &led[1];
    eye.led_prim = &led_prim;
    eye.body.objs = (DG_OBJS *)&head;
    eye.state = 1;
    for (int frame = 0; frame < 60; frame++)
        Phase0(&eye);
}

/* The communication tower's camera (s11a, 8000 of sight in the stage script) sees Snake in its
 * scene and raises the alarm the chase up the stairs waits for. */
static void Watch(void)
{
    MgsEnemySetCinema(1);
    assert(!Sees(3000));
    stage = "s11a";
    assert(Sees(3000) && Sees(ORIGINAL));
    GM_AlertMode = 0;
    Look();
    assert(GM_AlertMode == 3 && GM_AlertLevel == 255);
    stage = "s19a";
    GM_AlertMode = 0;
    assert(!Sees(3000));
    Look();
    assert(GM_AlertMode == 0);
}
#else
static void Watch(void) {}
#endif
#if defined(SIGHT_CAMERA)
TOPCOMMAND_STRUCT TOPCOMMAND;
#endif
#else
#define ORIGINAL 5000
#if defined(SIGHT_ENEMY) || defined(SIGHT_ZAKO11E) || defined(SIGHT_ZAKO11F)
#define ANGLE angle
#else
#define ANGLE range
#endif
#define SCALE MGS_SOLDIER_RANGE_SCALE

#if defined(SIGHT_ENEMY)
ENEMY_COMMAND EnemyCommand;
int COM_EYE_LENGTH = ORIGINAL, COM_ALERT_DECREMENT = 4;
int sna_current_item_8004FB38(void) { return 0; }
static WatcherWork guard;
#define SEEN guard.vision.field_B92
#define LAST guard.field_B94
#define COMMAND_ONE_GUARD() (EnemyCommand.field_0x08 = 1)
#define LOOK() (s00a_command_800C9E68(&guard), s00a_command_800C9D7C(&guard))
#elif defined(SIGHT_ZAKO11A)
COMMANDER ZAKO11ACommand;
int ZAKO11A_EYE_LENGTH = ORIGINAL;
static Work guard;
#define SEEN guard.vision.pad
#define LAST guard.field_B90
#define COMMAND_ONE_GUARD() (ZAKO11ACommand.n_watchers = 1)
#define LOOK() (CheckVision(&guard), UpdateAlert(&guard))
#elif defined(SIGHT_ZAKO11E)
ZAKO_COMMAND ZakoCommand_800DF280;
int ZAKO11E_EYE_LENGTH_800C3904 = ORIGINAL, ZAKO11E_ALERT_DECREMENT_800C38FC = 4;
static ZakoWork guard;
#define SEEN guard.vision.field_B92
#define LAST guard.field_B94
#define COMMAND_ONE_GUARD() (ZakoCommand_800DF280.field_0x08 = 1)
#define LOOK() (s11e_zk11ecom_800D8668(&guard), s11e_zk11ecom_800D8598(&guard))
#elif defined(SIGHT_ZAKO11F)
ZAKO11F_COMMAND Zako11FCommand_800D5AF8;
int ZAKO11F_EYE_LENGTH_800C3694 = ORIGINAL;
static Zako11FWork guard;
#define SEEN guard.vision.field_B92
#define LAST guard.field_B94
#define COMMAND_ONE_GUARD() (Zako11FCommand_800D5AF8.n_watchers = 1)
#define LOOK() (s11i_asiato_800CDD64(&guard), s11i_asiato_800CDC94(&guard))
#elif defined(SIGHT_S10)
Z10Commander Z10_Command;
int Z10_EyeLength = ORIGINAL;
static Work guard;
#define SEEN guard.vision.pad
#define LAST guard.field_B90
#define COMMAND_ONE_GUARD() (Z10_Command.n_watchers = 1)
#define LOOK() (CheckVision(&guard), UpdateAlert(&guard))
#elif defined(SIGHT_S14)
COMMANDER ZAKO14Command;
int ZAKO14_EYE_LENGTH = ORIGINAL;
static Work guard;
#define SEEN guard.vision.pad
#define LAST guard.field_B9C
#define COMMAND_ONE_GUARD() (ZAKO14Command.n_watchers = 1)
#define LOOK() (Z14_CheckVision(&guard), Z14_UpdateAlert(&guard))
#elif defined(SIGHT_S19)
S19COMMANDER S19_Command;
int S19EyeLength = ORIGINAL;
static S19Work guard;
#define SEEN guard.vision.pad
#define LAST guard.field_B90
#define COMMAND_ONE_GUARD() (S19_Command.n_watchers = 1)
#define LOOK() (s19a_800D220C(&guard), s19a_800D213C(&guard))
#endif

static void Guard(int alert_level)
{
    memset(&guard, 0, sizeof(guard));
    map.index = 1;
    map.hzd = &hzd;
    guard.control.map = &map;
    guard.target = &target;
    target.side = ENEMY_SIDE;
    guard.vision.length = ORIGINAL;
    guard.vision.ANGLE = 512;
    guard.alert_level = alert_level;
    GM_WhereList[0] = &guard.control;
    COMMAND_ONE_GUARD();
}

static int Sees(int distance)
{
    Guard(0);
    GM_PlayerPosition.vx = distance;
    LOOK();
    return SEEN == 2;
}

/* A guard who watches Snake on both sides of a scene. */
static void Watch(void)
{
    MgsEnemySetCinema(0);
    Guard(0);
    GM_PlayerPosition.vx = 24800; /* Alisson's scene */
    for (int frame = 0; frame < 40; frame++)
        LOOK();
    assert(SEEN == 2 && LAST == 2 && guard.alert_level >= 40 && guard.sn_dis == 24800);
    /* The scene: he loses Snake at once and calms down; he takes nobody for near. */
    MgsEnemySetCinema(1);
    LOOK();
    assert(SEEN == 0 && LAST == 0 && guard.alert_level < 40 && guard.sn_dis == MGS_ENEMY_BLIND_DISTANCE);
    for (int frame = 0; frame < 40; frame++)
        LOOK();
    assert(guard.alert_level == 0);
    /* In a full alert already, and in a duct (where a guard who lost Snake throws grenades at
     * alert 255): below 255 from the first frame. */
    Guard(255);
    SEEN = 2;
    LAST = 2;
    GM_PlayerPosition.vx = 700;
    GM_PlayerStatus = PLAYER_INTRUDE;
    LOOK();
    assert(SEEN == 0 && guard.alert_level < 255);
    GM_PlayerStatus = 0;
    /* The player is back: so is the guard's sight. */
    MgsEnemySetCinema(0);
    GM_PlayerPosition.vx = 24800;
    LOOK();
    assert(SEEN == 2 && guard.sn_dis == 24800);
}
#endif

int main(void)
{
    static const unsigned off[] = {0, MGS_MODERN_ALL & ~MGS_MODERN_ENEMY_RANGE};
    static const unsigned on[] = {MGS_MODERN_ENEMY_RANGE, MGS_MODERN_ALL};

    for (int i = 0; i < 2; i++)
    {
        /* Option off (Nostalgic, or unticked): the original eyes, in scenes too. */
        MgsVrExperienceConfigure(off[i]);
        for (int cinema = 0; cinema < 2; cinema++)
        {
            MgsEnemySetCinema(cinema);
            assert(Sees(300) && Sees(ORIGINAL) && !Sees(ORIGINAL + 1));
        }
        /* On: far in play, not at all on the cinema screen. */
        MgsVrExperienceConfigure(on[i]);
        MgsEnemySetCinema(0);
        assert(Sees(300) && Sees(ORIGINAL * SCALE) && !Sees(ORIGINAL * SCALE + 1));
        MgsEnemySetCinema(1);
        for (int distance = 100; distance < 30000; distance += 100)
            assert(!Sees(distance));
        Watch();
    }
    puts("mgs_modern_cinema_sight_test: ok");
    return 0;
}
