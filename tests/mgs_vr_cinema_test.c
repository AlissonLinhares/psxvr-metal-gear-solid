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
#include <assert.h>
#include <stdio.h>

int          GM_GameStatus;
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

#include "vr_cinema_helpers.inc"

static void Reset(void)
{
    GM_GameStatus = 0;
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
    puts("VR first person gives way to the cinema screen in every cinematic");
    return 0;
}
