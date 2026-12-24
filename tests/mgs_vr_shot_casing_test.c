/*
 * One spent case per shot (Alisson 2026-12-22: the VR pistol threw two, one to the right and one
 * to the left). The gun in the VR hand throws its own case out of its port (vr_firearm.gd); the
 * original casing sprite must not leave the same shot.
 *
 * Runs the game's own code: the weapons (weapon/*.c), the second hand and the M60
 * (chara/snake/vr_dual.c, vr_m60.c), the shot effects (anime/effect/bullet.c), the bullets
 * (okajima/bullet.c) and the VR channel (mgs_vr.c). Counts the casing sprites (texture wt_sud11)
 * of every weapon of the game. With VR off, on the VR cinema screen and for enemies the
 * original casings stay as they were.
 */
#include "mgs_native.h"
#undef fprintf
#include <assert.h>
#include <sys/types.h>
#include <libgte.h>
#include <libgpu.h>
#include "mgstype.h"
#include "libgv/libgv.h"
#include "libdg/libdg.h"
#include "game/game.h"
#include "weapon/weapon.h"
#include "anime/animconv/anime.h"
#include "strcode.h"
#include "mgs_vr.h"
#include "mgs_vr_m60.h"
#include "mgs_bonus_items.h"

void MgsVrDualAct(CONTROL *control, OBJECT *body, int current_item);
void MgsVrM60Act(CONTROL *control);
void MgsVrM60ShotEffects(SVECTOR *at);

short    linkvarbuf[96];
short    GM_Magazine, GM_MagazineMax, snake_weapon_idx_800BDCBA;
CONTROL *GM_PlayerControl;
SVECTOR  DG_ZeroVector;
MATRIX   DG_ZeroMatrix;

/* ------------------------------------------------------------------ what a shot leaves */

static int     casings, smokes, flashes, bullets, others;
static SVECTOR casing_speed;

void *NewAnime(MATRIX *world, int map, ANIMATION *anm)
{
    static int actor;

    (void)world;
    (void)map;
    switch (anm->tex)
    {
    case PCX_WT_SUD11:
        casings++;
        casing_speed = anm->pre_script->speed;
        break;
    case PCX_SMOKE:
        smokes++;
        break;
    default:
        flashes++;
    }
    return &actor;
}

static void Forget(void) { casings = smokes = flashes = bullets = others = 0; }

/* The other weapons' shots: they left the hand. */
void *NewRMissile(MATRIX *world, int side) { (void)world; (void)side; others++; return &others; }
void *NewAMissile(MATRIX *world, int side) { (void)world; (void)side; others++; return &others; }
void *NewTenage(SVECTOR *a, SVECTOR *b, int c, int d, int e) { (void)a; (void)b; (void)c; (void)d; (void)e; others++; return &others; }
void *NewBakudan(MATRIX *a, SVECTOR *b, int c, int d, void *e) { (void)a; (void)b; (void)c; (void)d; (void)e; others++; return &others; }
void *NewJirai(MATRIX *world, HZD_SEG *seg)
{
    static long long mine[256];

    (void)world;
    (void)seg;
    others++;
    return mine;
}

/* ------------------------------------------------------------------ actors, matrices */

typedef void (*ActFn)(void *);
static ActFn weapon_act;
static void *weapon_work;

void *GV_NewActor(int level, int size) { (void)level; return calloc(1, (size_t)size); }
void GV_SetNamedActor(void *actor, void *act, void *die, const char *name)
{
    (void)die;
    if (strcmp(name, "bullet.c") == 0)
    {
        bullets++;
        return;
    }
    weapon_act = (ActFn)act;
    weapon_work = actor;
}
void GV_DestroyActor(void *actor) { (void)actor; }
int  GV_RandU(int range) { return rand() % range; }
int  GV_RandS(int range) { return rand() % (2 * range) - range; }

static MATRIX at;
void DG_SetPos(MATRIX *m) { at = *m; }
void DG_SetPos2(SVECTOR *mov, SVECTOR *rot) { (void)mov; (void)rot; at = DG_ZeroMatrix; }
void DG_MovePos(SVECTOR *v)
{
    int row;

    for (row = 0; row < 3; row++)
        at.t[row] += (at.m[row][0] * v->vx + at.m[row][1] * v->vy + at.m[row][2] * v->vz) / 4096;
}
MATRIX *ReadRotMatrix(MATRIX *m) { *m = at; return m; }
MATRIX *RotMatrixYXZ(SVECTOR *rot, MATRIX *m) { (void)rot; *m = DG_ZeroMatrix; return m; }
void    ApplyRotMatrix(SVECTOR *in, VECTOR *out) { (void)in; memset(out, 0, sizeof(*out)); }
VECTOR *ApplyRotMatrixLV(VECTOR *in, VECTOR *out) { (void)in; memset(out, 0, sizeof(*out)); return out; }
VECTOR *Square0(VECTOR *in, VECTOR *out) { (void)in; memset(out, 0, sizeof(*out)); return out; }
long    MgsSquareRoot0(long value) { return value; }

static long long packs[2][4096];
DG_PRIM *DG_MakePrim(int type, int n, int chanl, SVECTOR *pos, RECT *rect)
{
    static DG_PRIM prim;

    (void)type;
    (void)n;
    (void)chanl;
    (void)pos;
    (void)rect;
    prim.packs[0] = packs[0];
    prim.packs[1] = packs[1];
    return &prim;
}
DG_TEX *DG_GetTexture(int name) { static DG_TEX texture; (void)name; return &texture; }

/* Snake's body and the weapon's model, all at the original gun's place, barrel along +z. */
static long long model_memory[256], body_memory[256];
static OBJECT    body;
static CONTROL   control;
static MAP       map;
MAP             *GM_GetMap(int id) { (void)id; return &map; }
static const MATRIX GUN = { { { -4096, 0, 0 }, { 0, 0, 4096 }, { 0, -4096, 0 } }, { 0, 1000, 0 } };

void GM_InitObjectNoRots(OBJECT_NO_ROTS *object, int model, int flag, int motion)
{
    (void)model;
    (void)flag;
    (void)motion;
    object->objs = (DG_OBJS *)model_memory;
    object->objs->world = GUN;
}

/* ------------------------------------------------------------------ the VR hands */

enum { FLAT, VR_HANDS, VR_CINEMA };
static const char *MODE[] = { "flat", "vr", "vr cinema" };

static void Pose(int second, int shots)
{
    MgsVrPose pose;

    memset(&pose, 0, sizeof(pose));
    pose.flags = MGS_VR_POSE_VALID | MGS_VR_AIM_VALID | MGS_VR_LENS;
    pose.forward[2] = pose.aim[2] = pose.second_aim[2] = 1.0f;
    pose.hand[1] = pose.second_hand[1] = 1200.0f;
    pose.second_hand[0] = 300.0f;
    pose.requests[0] = pose.requests[1] = pose.requests[2] = pose.requests[3] = MGS_VR_KEEP;
    pose.second_weapon = second;
    pose.second_shots = (unsigned)shots;
    MgsVrSetPose(&pose);
}

static void Enter(int mode)
{
    MgsVrConfigure(mode != FLAT);
    MgsVrSetView(mode == VR_HANDS ? MGS_VR_VIEW_GAMEPLAY : 0, NULL, NULL);
    if (mode != FLAT)
        Pose(-1, 0);
    MgsVrSetLauncherLoaded(1);
    Forget();
}

/* ------------------------------------------------------------------ every weapon */

typedef struct
{
    const char *name;
    void *(*create)(CONTROL *, OBJECT *, int, u_long *, int);
    int cartridge;  /* 1: fires cartridges, the VR gun throws one case per shot (vr_guns.gd "calibre") */
    int original;   /* casing sprites of one shot in the original: ALWAYS, or EVERY_THIRD of a burst */
} Weapon;
enum { NEVER, ALWAYS, EVERY_THIRD };

/* The game's weapon slots, in order (chara/snake/sna_init.c gSnakeWeapons). */
static const Weapon WEAPONS[] = {
    { "SOCOM", NewSOCOM, 1, ALWAYS },
    { "FA-MAS / MP5 SD", NewFAMAS, 1, EVERY_THIRD },
    { "Grenade", NewGrenade, 0, NEVER },
    { "Nikita", NewRCM, 0, NEVER },
    { "Stinger", NewAAM, 0, NEVER },
    { "Claymore", NewMine, 0, NEVER },
    { "C4", NewBomb, 0, NEVER },
    { "Stun grenade", NewStanGrenade, 0, NEVER },
    { "Chaff grenade", NewChaffGrenade, 0, NEVER },
    { "PSG1", NewRifle, 1, NEVER },
};
_Static_assert(sizeof(WEAPONS) / sizeof(WEAPONS[0]) == WP_Max, "A new weapon needs its line here");

static int failures;

static void Check(int ok, const char *what, const char *mode, int native, int shots, int wanted)
{
    if (!ok)
        failures++;
    printf("%s %-30s %-10s %2d shots: %2d original casings (%d wanted)\n", ok ? "ok  " : "FAIL", what, mode, native,
           shots, wanted);
}

/* The original casings `shots` rounds leave in `mode`. In the hands every case is the gun's own. */
static int Wanted(int original, int shots, int mode)
{
    if (mode == VR_HANDS || original == NEVER)
        return 0;
    return original == ALWAYS ? shots : (shots + 2) / 3;
}

static int Fired(void) { return bullets + others; }

/* Equips the weapon and holds / pulls its trigger until it fired `shots` times. */
static void Fire(int id, int mode, int shots)
{
    static u_long flags;
    int           frame;

    GM_Weapon = id;
    GM_Weapons[id] = 200;
    GM_Magazine = 25;
    flags = 0;
    assert(WEAPONS[id].create(&control, &body, 0, &flags, PLAYER_SIDE));
    /* The original PSG1 fires only through its scope (Snake hidden). */
    body.objs->flag = id == WP_Rifle && mode == FLAT ? DG_FLAG_INVISIBLE : 0;
    for (frame = 0; frame < 2000 && Fired() < shots; frame++)
    {
        /* The Nikita leaves some frames after the trigger; the others while it is down. */
        flags = id == WP_Nikita && frame % 20 ? WEAPON_TAKE : WEAPON_TAKE | WEAPON_TRIG;
        weapon_act(weapon_work);
    }
    assert(Fired() == shots);
}

static void TestWeapon(int id, int mode, int shots, const char *name)
{
    int wanted = Wanted(WEAPONS[id].original, shots, mode);

    Enter(mode);
    Fire(id, mode, shots);
    Check(casings == wanted, name, MODE[mode], shots, casings, wanted);
    /* Only the casing goes: the SOCOM's and the rifle's smoke and flash stay. */
    if (id == WP_Socom || id == WP_Famas)
        assert(smokes > 0);
    if (id == WP_Socom && GM_SilencerFlag < 0)
        assert(flashes == 3 * shots);
}

static void TestEveryWeapon(int mode)
{
    int id;

    for (id = 0; id < WP_Max; id++)
    {
        GM_GameLevel = 0;
        GM_SilencerFlag = -1;
        GM_Item = IT_None;
        /* 6 = whole FA-MAS casing rounds (one in three), within the SOCOM's magazine. */
        TestWeapon(id, mode, id == WP_Rifle ? 5 : 6, WEAPONS[id].name);
    }
    /* The suppressor fitted (the VR hand fits it as the equipped item). */
    GM_SilencerFlag = 1;
    GM_Item = IT_Suppressor;
    TestWeapon(WP_Socom, mode, 6, "SOCOM suppressed");
    assert(flashes == 0);
    GM_SilencerFlag = -1;
    GM_Item = IT_None;
    /* VERY EASY: the MP5 SD. */
    GM_GameLevel = -1;
    TestWeapon(WP_Famas, mode, 15, "MP5 SD burst");
    GM_GameLevel = 0;
    TestWeapon(WP_Famas, mode, 15, "FA-MAS burst");
}

/* ------------------------------------------------------------------ both hands, the M60 */

/* The game's order each frame (sna_init.c): the M60 first, then the second hand. */
static void SecondHand(int raw, int shots)
{
    Pose(raw, shots);
    MgsVrM60Act(&control);
    MgsVrDualAct(&control, &body, IT_None);
    assert(bullets == shots);
}

static void TestSecondHand(void)
{
    static const struct { const char *name; int raw, level, silencer; } GUNS[] = {
        { "SOCOM (second hand)", WP_Socom, 0, -1 },
        { "SOCOM suppressed (second hand)", WP_Socom, 0, 0 },
        { "FA-MAS (second hand)", WP_Famas, 0, -1 },
        { "MP5 SD (second hand)", WP_Famas, -1, -1 },
        { "PSG1 (second hand)", WP_Rifle, 0, -1 },
        { "M60", MGS_VR_M60, 0, -1 },
    };
    unsigned index;

    for (index = 0; index < sizeof(GUNS) / sizeof(GUNS[0]); index++)
    {
        Enter(VR_HANDS);
        GM_GameLevel = GUNS[index].level;
        GM_SilencerFlag = GUNS[index].silencer;
        for (; bullets == 0;)
            SecondHand(GUNS[index].raw, 6);
        Check(casings == 0, GUNS[index].name, "vr", 6, casings, 0);
        assert(GUNS[index].raw == WP_Rifle || smokes > 0);
    }
    GM_GameLevel = 0;
    GM_SilencerFlag = -1;
    /* The escape jeep's gunner fires its own bullets and calls these effects. */
    Enter(VR_HANDS);
    Pose(MGS_VR_M60, 0);
    MgsVrAimSecond(1);
    for (index = 0; index < 6; index++)
        MgsVrM60ShotEffects(&control.mov);
    MgsVrAimSecond(0);
    Check(casings == 0, "M60 on the escape jeep", "vr", 6, casings, 0);
    /* A gun in each hand, both firing. */
    Enter(VR_HANDS);
    Fire(WP_Socom, VR_HANDS, 6);
    bullets = 0;
    SecondHand(WP_Famas, 6);
    Check(casings == 0, "SOCOM + FA-MAS, both hands", "vr", 12, casings, 0);
}

/* ------------------------------------------------------------------ everybody else */

/* Enemies, Meryl, Liquid and the cutscenes call the effects themselves: untouched, also in VR
 * and right after the player's own shots. */
static void TestEnemies(void)
{
    MATRIX gun = GUN;
    int    mode, shot;

    for (mode = FLAT; mode <= VR_CINEMA; mode++)
    {
        Enter(mode);
        Fire(WP_Socom, mode, 6);
        if (mode == VR_HANDS)
        {
            bullets = 0;
            SecondHand(WP_Socom, 3);
        }
        Forget();
        for (shot = 0; shot < 15; shot++)
            AN_BulletSmoke(&gun, 0);
        Check(casings == 5, "Enemy rifle", MODE[mode], 15, casings, 5);
        Forget();
        for (shot = 0; shot < 6; shot++)
            AN_SocomFlash(&gun, &gun, shot & 1);
        Check(casings == 6, "Enemy pistol", MODE[mode], 6, casings, 6);
        /* Still thrown out of the gun (sideways is this gun's x). */
        assert(casing_speed.vx != 0);
    }
}

int main(void)
{
    control.map = &map;
    GM_PlayerControl = &control;
    body.objs = (DG_OBJS *)body_memory;
    body.objs->objs[0].world = GUN;
    TestEveryWeapon(FLAT);
    TestEveryWeapon(VR_CINEMA);
    TestEveryWeapon(VR_HANDS);
    TestSecondHand();
    TestEnemies();
    printf("mgs_vr_shot_casing_test: %d failures\n", failures);
    return failures != 0;
}
