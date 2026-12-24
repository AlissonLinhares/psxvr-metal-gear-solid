/*
 * VR cinema screen: the first-person view must give way to the game's own camera (shown on
 * the VR cinema screen) in every cinematic, not only recorded demos. Regression for the Dock
 * elevator ride, a script cut-in camera with the pad taken from the player, which stayed in
 * first person and looked frozen.
 */
#include "mgs_native.h"
#undef fprintf
#include "libgv/libgv.h"
#include "libdg/libdg.h"
#include "game/game.h"
#include "mgs_enemy_range.h"
#include "mgs_vr_experience.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

int          GM_GameStatus;
int          GM_PlayerStatus;
static int   dword_800ABA90;
CAMERA       GM_CameraList[8];
static int   vr = 1;
static int   MgsVrEnabled(void) { return vr; }
GM_CameraSystemWork GM_Camera;
CONTROL     *GM_PlayerControl;
OBJECT      *GM_PlayerBody;
static int   first_person = 1;
static CONTROL control;
static OBJECT  body;
static DG_OBJS objs;

int MgsFirstPersonEnabled(void) { return first_person; }
static int missile;
static int MissileFromHands(void) { return missile; }
/* camera.c: set by takabe/rasen.c to the stairwell camera callback. */
static TGMCameraFunc MgsRasenCamera;
static void RasenCamera(void) {}
/* camera.c: set by kojo/hind.c while the Hind boss lives. */
static int MgsHindFight;
/* camera.c: set by animal/liquid while Liquid opens the rooftop fight. */
static int MgsLiquidIntro;
/* camera.c: the escape jeep's gunner with the VR M60 (mgs_vr_m60.c). */
int GV_Time;
static int m60_gunner;
static int MgsVrM60Gunner(int tick) { (void)tick; return m60_gunner; }

/* FirstPersonUpdate publishes the view it chose; FirstPersonNoteCinema reads it back. */
#define MGS_VR_VIEW_GAMEPLAY 1
static int FirstPersonGameplayActive(void);
static void MgsVrGetView(unsigned *flags, int eye[3], int facing[2])
{
    (void)eye;
    (void)facing;
    *flags = FirstPersonGameplayActive() ? MGS_VR_VIEW_GAMEPLAY : 0;
}

#include "vr_cinema_helpers.inc"

static void Reset(void)
{
    GM_GameStatus = 0;
    GM_PlayerStatus = 0;
    dword_800ABA90 = 0;
    memset(GM_CameraList, 0, sizeof(GM_CameraList));
    vr = 1;
    GM_Camera.first_person = 0;
    GM_Camera.flag = 0;
    body.objs = &objs;
    GM_PlayerControl = &control;
    GM_PlayerBody = &body;
    first_person = 1;
}

static void ExpectCinema(int status, const char *what)
{
    Reset();
    GM_GameStatus = status;
    if (FirstPersonGameplayActive()) {
        fprintf(stderr, "first person stayed active during %s\n", what);
        assert(0);
    }
}

/* Do the guards see Snake in this frame? */
static int GuardsBlind(void)
{
    FirstPersonNoteCinema();
    return MgsEnemyBlind();
}

/* The guards' long sight is off exactly while the cinema screen is on (Alisson 2026-12-24:
 * they killed Snake during a scene; heliport s01a, status and flag from his log). */
static void GuardsAreBlindInScenes(void)
{
    MgsVrExperienceConfigure(MGS_MODERN_ENEMY_RANGE);
    Reset();
    assert(!GuardsBlind());
    GM_GameStatus = 0x10000020;
    assert((GM_GameStatus & STATE_PADRELEASE) && GuardsBlind());
    GM_GameStatus = STATE_CUT_IN;
    assert(GuardsBlind());
    GM_GameStatus = STATE_DEMO;
    assert(GuardsBlind());
    GM_GameStatus = 0;
    GM_Camera.flag = 0x200;
    assert(GuardsBlind());
    /* Played on the flat screen, not watched: binoculars and scopes, first person off. */
    Reset();
    GM_Camera.first_person = 1;
    assert(!FirstPersonGameplayActive() && !GuardsBlind());
    GM_GameStatus = STATE_PADRELEASE;
    assert(GuardsBlind());
    Reset();
    first_person = 0;
    assert(!GuardsBlind());
    GM_GameStatus = STATE_PADRELEASE;
    assert(GuardsBlind());
    /* The option off, or no VR: the original scenes. */
    Reset();
    GM_GameStatus = STATE_PADRELEASE;
    MgsVrExperienceConfigure(0);
    assert(!GuardsBlind());
    MgsVrExperienceConfigure(MGS_MODERN_ALL & ~MGS_MODERN_ENEMY_RANGE);
    assert(!GuardsBlind());
    MgsVrExperienceConfigure(MGS_MODERN_ALL);
    vr = 0;
    assert(!GuardsBlind());
    Reset();
    assert(!GuardsBlind());
}

int main(void)
{
    _set_error_mode(_OUT_TO_STDERR);
    Reset();
    assert(FirstPersonGameplayActive());
    /* Ordinary play states keep first person. */
    Reset();
    GM_GameStatus = STATE_PAUSE_ONLY | STATE_RADAR_OFF | STATE_NVG;
    assert(FirstPersonGameplayActive());

    ExpectCinema(STATE_DEMO, "a recorded demo");
    ExpectCinema(STATE_PADDEMO, "a scripted walk");
    ExpectCinema(STATE_CUT_IN, "a script cut-in camera");
    ExpectCinema(STATE_PADRELEASE, "a scene that takes the pad from the player");
    /* The Dock elevator ride: cut-in camera, pad taken, menus off. */
    ExpectCinema(STATE_CUT_IN | STATE_PADRELEASE | STATE_PAUSE_ONLY, "the elevator ride");
    ExpectCinema(STATE_GAME_OVER, "game over");

    Reset();
    GM_Camera.flag = 0x2;
    assert(!FirstPersonGameplayActive());
    Reset();
    GM_Camera.first_person = 1;
    assert(!FirstPersonGameplayActive());
    Reset();
    first_person = 0;
    assert(!FirstPersonGameplayActive());
    /* Physical lenses: a flying Nikita missile's trap cameras do not take the player's view. */
    Reset();
    missile = 1;
    GM_GameStatus = STATE_CUT_IN;
    GM_Camera.flag = 0x2;
    assert(FirstPersonGameplayActive());
    ExpectCinema(STATE_PADRELEASE, "a pad-less scene with a missile flying");
    ExpectCinema(STATE_DEMO, "a recorded demo with a missile flying");
    missile = 0;
    /* Ducts: their first-person view is played in VR, not shown on the cinema screen. */
    Reset();
    GM_Camera.first_person = 1;
    GM_PlayerStatus = PLAYER_INTRUDE;
    assert(FirstPersonGameplayActive());
    vr = 0;
    assert(!FirstPersonGameplayActive());
    Reset();
    GM_Camera.first_person = 1;
    GM_PlayerStatus = PLAYER_INTRUDE;
    GM_GameStatus = STATE_PADRELEASE;
    assert(!FirstPersonGameplayActive());
    /* The camera behind a truck is played; a script camera above it is not. */
    Reset();
    GM_CameraList[3].field_10_param1 = 1;
    GM_CameraList[5].field_10_param1 = 1;
    GM_GameStatus = STATE_BEHIND_CAMERA | STATE_CUT_IN;
    dword_800ABA90 = 8;
    assert(FirstPersonGameplayActive());
    dword_800ABA90 = 8 | 0x20;
    assert(!FirstPersonGameplayActive());
    /* Blast furnace ledge corner (s13a): a map camera zone below the wall press camera
     * switching in, or a script taking the pad, keeps the corner camera played. */
    Reset();
    GM_GameStatus = STATE_BEHIND_CAMERA | STATE_CUT_IN | STATE_PADRELEASE;
    dword_800ABA90 = 8 | 2;
    assert(FirstPersonGameplayActive());
    GM_GameStatus = STATE_BEHIND_CAMERA;
    GM_Camera.flag = 2;
    assert(FirstPersonGameplayActive());
    Reset();
    GM_CameraList[3].field_10_param1 = 1;
    GM_GameStatus = STATE_CUT_IN;
    dword_800ABA90 = 8;
    assert(!FirstPersonGameplayActive());
    /* Blast furnace ledge (s13a): its map camera follows Snake (param1 0) as a cut-in; played. */
    Reset();
    GM_GameStatus = STATE_CUT_IN;
    dword_800ABA90 = 2;
    GM_CameraList[1].trg.pad = 3;
    assert(FirstPersonGameplayActive());
    vr = 0;
    assert(!FirstPersonGameplayActive());
    vr = 1;
    GM_GameStatus = STATE_CUT_IN | STATE_PADRELEASE;
    assert(!FirstPersonGameplayActive());
    GM_GameStatus = STATE_CUT_IN;
    GM_PlayerStatus = PLAYER_PAD_OFF;
    assert(!FirstPersonGameplayActive());
    /* Heliport truck: map camera 2 set as a cut-in without alert mask. */
    Reset();
    GM_GameStatus = STATE_CUT_IN;
    dword_800ABA90 = 4 | 2;
    GM_CameraList[2].field_10_param1 = 1;
    GM_CameraList[2].trg.pad = 1;
    assert(FirstPersonGameplayActive());
    vr = 0;
    assert(!FirstPersonGameplayActive());
    vr = 1;
    /* Cinematic cut-ins carry the alert mask, or take the pad: they stay on the cinema screen. */
    GM_CameraList[2].trg.pad = 3;
    assert(!FirstPersonGameplayActive());
    GM_CameraList[2].trg.pad = 1;
    GM_GameStatus = STATE_CUT_IN | STATE_PADRELEASE;
    assert(!FirstPersonGameplayActive());
    GM_GameStatus = STATE_CUT_IN;
    GM_PlayerStatus = PLAYER_PAD_OFF;
    assert(!FirstPersonGameplayActive());
    GM_CameraList[2].trg.pad = 0;
    /* Communications tower stairwell: its spiral camera is flagged like an event camera, but is played. */
    Reset();
    MgsRasenCamera = RasenCamera;
    GM_Camera.callback[1] = RasenCamera;
    GM_Camera.flag = 0x2;
    assert(FirstPersonGameplayActive());
    /* A cut-in map camera on the stairs (beside the level 6 door) stays first person too. */
    GM_GameStatus = STATE_CUT_IN;
    dword_800ABA90 = 1 << 2;
    GM_CameraList[2].trg.pad = 3;
    assert(FirstPersonGameplayActive());
    /* So does the stairwell while Snake is down or busy (no pad). */
    GM_PlayerStatus = PLAYER_PAD_OFF;
    assert(FirstPersonGameplayActive());
    /* A scripted cut-in shot (cat_in.c hides Snake from the guards) is watched. */
    GM_PlayerStatus = PLAYER_NOT_SIGHT;
    assert(!FirstPersonGameplayActive());
    GM_PlayerStatus = 0;
    GM_GameStatus = STATE_PADRELEASE;
    assert(!FirstPersonGameplayActive());
    GM_GameStatus = 0;
    /* Native subjective views (Triangle view, scopes) keep their own camera. */
    GM_Camera.first_person = 1;
    assert(!FirstPersonGameplayActive());
    GM_Camera.first_person = 0;
    GM_Camera.flag = 0x202;
    assert(!FirstPersonGameplayActive());
    GM_Camera.callback[1] = NULL;
    GM_Camera.flag = 0x2;
    assert(!FirstPersonGameplayActive());
    /* Hind fight: the cut-in map cameras by the roof railings stay first person. */
    Reset();
    GM_CameraList[2].field_10_param1 = 1;
    GM_GameStatus = STATE_CUT_IN;
    dword_800ABA90 = 1 << 2;
    GM_CameraList[2].trg.pad = 3;
    assert(!FirstPersonGameplayActive());
    MgsHindFight = 1;
    assert(FirstPersonGameplayActive());
    vr = 0;
    assert(!FirstPersonGameplayActive());
    vr = 1;
    /* Scripted shots, pad-less moments, scenes and the native subjective views still give way. */
    GM_PlayerStatus = PLAYER_NOT_SIGHT;
    assert(!FirstPersonGameplayActive());
    GM_PlayerStatus = PLAYER_PAD_OFF;
    assert(!FirstPersonGameplayActive());
    GM_PlayerStatus = 0;
    GM_GameStatus = STATE_CUT_IN | STATE_PADRELEASE;
    assert(!FirstPersonGameplayActive());
    GM_GameStatus = STATE_CUT_IN | STATE_PADDEMO;
    assert(!FirstPersonGameplayActive());
    GM_GameStatus = STATE_CUT_IN;
    GM_Camera.first_person = 1;
    assert(!FirstPersonGameplayActive());
    GM_Camera.first_person = 0;
    GM_Camera.flag = 0x2;
    assert(!FirstPersonGameplayActive());
    MgsHindFight = 0;
    /*
     * Liquid on top of REX (s18a): his opening (the rules, the countdown appearing) takes the
     * pad under his own cameras; VR stays in Snake's eyes. Only that opening, not other scenes.
     */
    Reset();
    GM_GameStatus = STATE_PADRELEASE;
    assert(!FirstPersonGameplayActive());
    MgsLiquidIntro = 1;
    assert(FirstPersonGameplayActive());
    vr = 0;
    assert(!FirstPersonGameplayActive());
    vr = 1;
    /* Recorded demos, scripted walks, a game over and the native subjective views still give way. */
    GM_GameStatus = STATE_PADRELEASE | STATE_DEMO;
    assert(!FirstPersonGameplayActive());
    GM_GameStatus = STATE_PADRELEASE | STATE_PADDEMO;
    assert(!FirstPersonGameplayActive());
    GM_GameStatus = STATE_PADRELEASE | STATE_GAME_OVER;
    assert(!FirstPersonGameplayActive());
    GM_GameStatus = STATE_PADRELEASE;
    GM_Camera.first_person = 1;
    assert(!FirstPersonGameplayActive());
    GM_Camera.first_person = 0;
    GM_Camera.flag = 0x200;
    assert(!FirstPersonGameplayActive());
    GM_Camera.flag = 0;
    /* The fight itself (pad back, flag cleared) is ordinary first person. */
    MgsLiquidIntro = 0;
    GM_GameStatus = 0;
    assert(FirstPersonGameplayActive());
    /* Manning the escape jeep with the VR M60: first person over the jeep's own camera, the
     * script's scenes (pad taken) and the flat game still give way. */
    Reset();
    GM_GameStatus = STATE_CUT_IN;
    GM_Camera.first_person = 1;
    m60_gunner = 1;
    assert(FirstPersonGameplayActive());
    GM_GameStatus = STATE_CUT_IN | STATE_PADRELEASE;
    assert(!FirstPersonGameplayActive());
    GM_GameStatus = STATE_CUT_IN;
    vr = 0;
    assert(!FirstPersonGameplayActive());
    vr = 1;
    m60_gunner = 0;
    assert(!FirstPersonGameplayActive());
    GuardsAreBlindInScenes();
    puts("VR first person gives way to the cinema screen in every cinematic");
    return 0;
}
