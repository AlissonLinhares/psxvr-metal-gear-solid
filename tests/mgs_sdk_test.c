#include "mgs_native.h"
#undef fprintf
#include "game/game.h"
#include "mgs_controller_ports.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>
#include <SDL3/SDL.h>
#include <libapi.h>
#include <libpad.h>
#include <libspu.h>
#include <psyz/input.h>
#include <psyz/system.h>

static Uint16 rumble_low, rumble_high;
static int rumble_calls;
static int replaying;
int GM_PlayerStatus;
GV_PAD GV_PadData[4];
extern int _spu_rev_offsetaddr;

/* Pinned SDL's internal keyboard entry points keep synthetic input in-process. */
extern bool SDL_InitKeyboard(void);
extern void SDL_QuitKeyboard(void);
extern void SDL_AddKeyboard(SDL_KeyboardID id, const char *name);
extern void SDL_RemoveKeyboard(SDL_KeyboardID id);
extern bool SDL_SendKeyboardKey(Uint64 timestamp, SDL_KeyboardID id, int rawcode,
                                SDL_Scancode scancode, bool down);
extern void Psyz_PadsPoll(void);

int MgsInputMovieReplaying(void) { return replaying; }
int MgsInputMovieSupportsRumble(int port)
{
    return replaying ? port == 0 : Psyz_PadsSupportsRumble(port);
}

static bool SDLCALL RecordRumble(void *user, Uint16 low, Uint16 high)
{
    (void)user;
    rumble_low = low;
    rumble_high = high;
    ++rumble_calls;
    return true;
}

static SDL_JoystickID AttachController(int rumble)
{
    SDL_VirtualJoystickDesc desc;
    SDL_INIT_INTERFACE(&desc);
    desc.type = SDL_JOYSTICK_TYPE_GAMEPAD;
    desc.name = "MGS SDK test controller";
    desc.naxes = SDL_GAMEPAD_AXIS_COUNT;
    desc.nbuttons = SDL_GAMEPAD_BUTTON_COUNT;
    desc.axis_mask = (1u << SDL_GAMEPAD_AXIS_COUNT) - 1;
    desc.button_mask = (1u << SDL_GAMEPAD_BUTTON_COUNT) - 1;
    desc.Rumble = rumble ? RecordRumble : NULL;
    return SDL_AttachVirtualJoystick(&desc);
}

static void DisablePhysicalControllers(void)
{
    const char *drivers[] = {
        SDL_HINT_JOYSTICK_HIDAPI, SDL_HINT_JOYSTICK_RAWINPUT,
        SDL_HINT_JOYSTICK_DIRECTINPUT, SDL_HINT_JOYSTICK_WGI,
        SDL_HINT_JOYSTICK_GAMEINPUT, SDL_HINT_XINPUT_ENABLED
    };
    for (unsigned i = 0; i < sizeof(drivers) / sizeof(drivers[0]); ++i) {
        assert(SDL_SetHintWithPriority(drivers[i], "0", SDL_HINT_OVERRIDE));
    }
}

static void ReadFrame(int port, unsigned char frame[PSYZ_PAD_BUF_LEN])
{
    SDL_UpdateJoysticks();
    Psyz_PadsPoll();
    Psyz_PadsGet(port, (char *)frame, PSYZ_PAD_BUF_LEN);
}

static void PressPortKey(int repeat)
{
    SDL_Event event = {0};
    event.type = SDL_EVENT_KEY_DOWN;
    event.key.scancode = SDL_SCANCODE_F2;
    event.key.repeat = repeat != 0;
    assert(SDL_PushEvent(&event));
    Psyz_PadsPoll();
}

/*
 * Regression (Psycho Mantis): RE:INTEGRAL has one controller port. F2 and L3+R3 used to
 * swap the host input to port 2 and an on-screen prompt asked for it; the fight stalled
 * until the player did. Neither shortcut may move the input any more.
 */
static void TestNoPortSwap(SDL_Joystick *controller)
{
    unsigned char original[2][PSYZ_PAD_BUF_LEN], frame[PSYZ_PAD_BUF_LEN];
    assert(Psyz_PadsHostPort(-1) == -1 && Psyz_PadsHostPort(2) == -1);
    GM_PlayerStatus = PLAYER_SECOND_AVAILABLE;
    for (int port = 0; port < 2; ++port)
        ReadFrame(port, original[port]);
    for (int cycle = 0; cycle < 3; ++cycle) {
        PressPortKey(0);
        PressPortKey(1);
        assert(Psyz_PadsHostPort(0) == 0 && Psyz_PadsHostPort(1) == 1);
        for (int button = SDL_GAMEPAD_BUTTON_LEFT_STICK; button <= SDL_GAMEPAD_BUTTON_RIGHT_STICK; ++button)
            assert(SDL_SetJoystickVirtualButton(controller, button, true));
        ReadFrame(0, frame);
        ReadFrame(0, frame);
        assert(Psyz_PadsHostPort(0) == 0 && Psyz_PadsHostPort(1) == 1);
        for (int button = SDL_GAMEPAD_BUTTON_LEFT_STICK; button <= SDL_GAMEPAD_BUTTON_RIGHT_STICK; ++button)
            assert(SDL_SetJoystickVirtualButton(controller, button, false));
        ReadFrame(0, frame);
        assert(!memcmp(frame, original[0], sizeof(frame)));
        ReadFrame(1, frame);
        assert(!memcmp(frame, original[1], sizeof(frame)));
    }
    GM_PlayerStatus = 0;
}

static void ClearPads(void)
{
    memset(GV_PadData, 0, sizeof(GV_PadData));
}

/*
 * While Mantis offers the second port, port 2 mirrors port 1 (configured and raw views)
 * and the game is told the second controller is in use from the first frame, input or not.
 * Outside the fight both ports stay apart and the flag is left alone.
 */
static void TestPortMerge(void)
{
    ClearPads();
    GM_PlayerStatus = 0;
    GV_PadData[0].status = PAD_CROSS;
    GV_PadData[2].status = PAD_CROSS;
    GV_PadData[1].status = PAD_TRIANGLE;
    MgsControllerPortsMerge();
    assert(GV_PadData[1].status == PAD_TRIANGLE && GV_PadData[3].status == 0);
    assert(!(GM_PlayerStatus & PLAYER_SECOND_CONTROLLER));

    ClearPads();
    GM_PlayerStatus = PLAYER_SECOND_AVAILABLE;
    MgsControllerPortsMerge();
    assert(GM_PlayerStatus & PLAYER_SECOND_CONTROLLER);
    for (int frame = 0; frame < 4; ++frame) {
        const u_short buttons[] = {PAD_SQUARE, PAD_UP | PAD_CIRCLE, 0, PAD_TRIANGLE};
        GV_PadData[0].status = buttons[frame];
        GV_PadData[0].press = buttons[frame];
        GV_PadData[0].release = (u_short)~buttons[frame];
        GV_PadData[0].dir = (short)(frame * 512);
        GV_PadData[0].left_dx = (unsigned char)(frame * 60);
        GV_PadData[2] = GV_PadData[0];
        GV_PadData[2].status |= PAD_START;
        GV_PadData[1].status = PAD_SELECT;
        GV_PadData[3].status = PAD_SELECT;
        MgsControllerPortsMerge();
        assert(!memcmp(&GV_PadData[1], &GV_PadData[0], sizeof(GV_PAD)));
        assert(!memcmp(&GV_PadData[3], &GV_PadData[2], sizeof(GV_PAD)));
        assert(GM_PlayerStatus & PLAYER_SECOND_CONTROLLER);
    }

    /* Snake's own port choice (sna_init.c) now always lands on port 2 with the player's input. */
    GV_PadData[0].status = PAD_CROSS;
    MgsControllerPortsMerge();
    assert((GV_PadData[1].status | GV_PadData[1].release) != 0);
    GM_PlayerStatus = 0;
    ClearPads();
}

static void TestAnalogAxes(SDL_Joystick *controllers[2])
{
    const Sint16 axes[][4] = {
        {-32768, 32767, -16384, 16384},
        {32767, -32768, 16384, -16384},
        {-1, 0, 255, 256},
        {0, 0, 0, 0}
    };
    const unsigned char bytes[][4] = {
        {64, 192, 0, 255}, {192, 64, 255, 0},
        {128, 129, 127, 128}, {128, 128, 128, 128}
    };
    unsigned char frame[PSYZ_PAD_BUF_LEN];
    for (unsigned sample = 0; sample < sizeof(axes) / sizeof(axes[0]); ++sample) {
        for (int port = 0; port < 2; ++port) {
            for (int axis = 0; axis < 4; ++axis)
                assert(SDL_SetJoystickVirtualAxis(controllers[port], axis, axes[sample][axis]));
            assert(SDL_SetJoystickVirtualButton(controllers[port],
                port ? SDL_GAMEPAD_BUTTON_NORTH : SDL_GAMEPAD_BUTTON_SOUTH, true));
            ReadFrame(port, frame);
            assert(frame[0] == 0 && frame[1] == PSYZ_CTRL_ANALOG_PAD);
            assert(frame[2] == 0xff && frame[3] == (port ? 0xef : 0xbf));
            assert(memcmp(frame + 4, bytes[sample], sizeof(bytes[sample])) == 0);
        }
    }
    for (int port = 0; port < 2; ++port)
        assert(SDL_SetJoystickVirtualButton(controllers[port],
            port ? SDL_GAMEPAD_BUTTON_NORTH : SDL_GAMEPAD_BUTTON_SOUTH, false));
}

static void TestModeSwitch(SDL_Joystick *controller)
{
    unsigned char frame[PSYZ_PAD_BUF_LEN];
    const unsigned char digital[] = {0, PSYZ_CTRL_DIGITAL_PAD, 0xff, 0xff, 0, 0, 0, 0};
    assert(SDL_SetJoystickVirtualAxis(controller, SDL_GAMEPAD_AXIS_LEFTX, 32767));
    assert(PadSetMainMode(0, 0, 3));
    ReadFrame(0, frame);
    assert(memcmp(frame, digital, sizeof(digital)) == 0);
    assert(PadInfoMode(0, InfoModeCurID, 0) == 4);
    assert(PadInfoMode(0x10, InfoModeCurID, 0) == 7);
    assert(PadSetMainMode(0, 1, 3));
    ReadFrame(0, frame);
    assert(frame[1] == PSYZ_CTRL_ANALOG_PAD && frame[6] == 255);
    assert(PadInfoMode(0, InfoModeCurID, 0) == 7);
    assert(!PadSetMainMode(0, 2, 0));
}

static void TestKeyboardOnly(void)
{
    const SDL_KeyboardID keyboard = 0x7fffffff;
    const unsigned char expected[] = {0, PSYZ_CTRL_ANALOG_PAD, 0xef, 0xbf, 128, 128, 128, 128};
    unsigned char frame[PSYZ_PAD_BUF_LEN];
    assert(SDL_InitKeyboard());
    SDL_AddKeyboard(keyboard, "MGS SDK test keyboard");
    assert(SDL_HasKeyboard());
    PadStartCom();
    assert(SDL_SendKeyboardKey(0, keyboard, 0, SDL_SCANCODE_UP, true));
    assert(SDL_SendKeyboardKey(0, keyboard, 0, SDL_SCANCODE_X, true));
    ReadFrame(0, frame);
    assert(memcmp(frame, expected, sizeof(expected)) == 0);
    ReadFrame(1, frame);
    for (unsigned i = 0; i < sizeof(frame); ++i)
        assert(frame[i] == 0xff);
    PressPortKey(0);
    ReadFrame(0, frame);
    assert(!memcmp(frame, expected, sizeof(expected)));
    ReadFrame(1, frame);
    for (unsigned i = 0; i < sizeof(frame); ++i)
        assert(frame[i] == 0xff);
    assert(SDL_SendKeyboardKey(0, keyboard, 0, SDL_SCANCODE_UP, false));
    assert(SDL_SendKeyboardKey(0, keyboard, 0, SDL_SCANCODE_X, false));
    ReadFrame(0, frame);
    assert(frame[2] == 0xff && frame[3] == 0xff);
    PadStopCom();
    SDL_RemoveKeyboard(keyboard);
    SDL_QuitKeyboard();
}

static void TestRumble(PsyzVSyncCb on_frame)
{
    unsigned char actuators[8] = {1, 128};
    char alignment[6] = {0, 1, -1, -1, -1, -1};
    assert(PadGetState(0) == PadStateStable);
    assert(PadGetState(1) == PadStateDiscon);
    assert(PadInfoAct(0, -1, 0) == 2);
    assert(PadInfoAct(0, 0, InfoActSub) == 2);
    assert(PadInfoAct(0, 1, InfoActSize) == 1);
    PadSetAct(0, actuators, sizeof(actuators));
    assert(PadSetActAlign(0, alignment));
    on_frame();
    assert(rumble_calls > 0 && rumble_low == 32896 && rumble_high == 65535);
    actuators[0] = 0;
    actuators[1] = 255;
    on_frame();
    assert(rumble_low == 65535 && rumble_high == 0);
    int before_replay = rumble_calls;
    replaying = 1;
    on_frame();
    assert(rumble_calls == before_replay);
    replaying = 0;
    PadStopCom();
    assert(!Psyz_PadsRunning());
    assert(rumble_low == 0 && rumble_high == 0);
    int calls_after_stop = rumble_calls;
    on_frame();
    assert(rumble_calls == calls_after_stop);
    assert(PadGetState(0) == PadStateDiscon);
}

static void TestControllers(void)
{
    unsigned char first[PSYZ_PAD_BUF_LEN], second[PSYZ_PAD_BUF_LEN];
    SDL_JoystickID devices[2];
    SDL_Joystick *controllers[2];
    DisablePhysicalControllers();
    assert(SDL_Init(SDL_INIT_GAMEPAD));
    for (int port = 0; port < 2; ++port) {
        devices[port] = AttachController(port == 0);
        assert(devices[port] != 0 && SDL_IsGamepad(devices[port]));
        controllers[port] = SDL_OpenJoystick(devices[port]);
        assert(controllers[port]);
    }
    PadInitDirect(first, second);
    MgsControllerPortsInit();
    assert(!Psyz_PadsRunning());
    for (int port = 0; port < 2; ++port)
        assert(Psyz_PadsSetKind(port, 0, PSYZ_CTRL_QUERY_KIND) == PSYZ_CTRL_ANALOG_PAD);
    PadStartCom();
    assert(Psyz_PadsRunning());
    PsyzVSyncCb on_frame = Psyz_SetVSyncCb(NULL);
    assert(on_frame);
    TestAnalogAxes(controllers);
    TestModeSwitch(controllers[0]);
    TestNoPortSwap(controllers[0]);
    TestRumble(on_frame);
    for (int port = 0; port < 2; ++port) {
        SDL_CloseJoystick(controllers[port]);
        assert(SDL_DetachVirtualJoystick(devices[port]));
    }
    TestKeyboardOnly();
    SDL_Quit();
}

static void TestReverbReservation(void)
{
    long records[16];
    _spu_rev_offsetaddr = 0xf000;
    assert(SpuInitMalloc(8, (char *)records) == 8);
    assert(SpuReserveReverbWorkArea(SPU_ON) == SPU_ON);
    assert(SpuMallocWithStartAddr(0x78000, 64) == -1);
    assert(SpuReserveReverbWorkArea(SPU_OFF) == SPU_OFF);
    long allocation = SpuMallocWithStartAddr(0x78000, 64);
    assert(allocation == 0x78000);
    assert(SpuReserveReverbWorkArea(SPU_ON) == SPU_OFF);
    SpuFree((unsigned long)allocation);
    assert(SpuReserveReverbWorkArea(SPU_ON) == SPU_ON);
    assert(SpuReserveReverbWorkArea(2) == SPU_ERROR);
}

int main(void)
{
    TestControllers();
    TestPortMerge();
    TestReverbReservation();
    puts("Analog sticks, keyboard buttons, controller modes, one controller port (no F2/L3+R3 swap, Mantis port merge), SDL vibration, stop behavior, and SPU reservation passed.");
    return 0;
}
