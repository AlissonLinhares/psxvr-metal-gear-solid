/*
 * VR seat on the escape jeep (include/mgs_vr_ride.h). Regression (Alisson 2026-12-22: "the camera
 * on the jeep keeps jumping, strange jolts"): the headset stood on the gunner's animated body and
 * looked along his aim, which the game throws about at random on every hit and bump.
 *
 * The game's own gunner (s19b jeep_sne.c, real matrices and easing) drives a weaving jeep here.
 * Both views are measured from the jeep: the old one (his body, his head's height, his aim) and
 * the seat the headset gets now.
 */
#include "mgs_native.h"
#undef fprintf
#include "overlays/s19b/escape.h"
#include "mgs_vr_ride.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

EscapeSystem Takabe_JeepSystem;
GM_CameraSystemWork GM_Camera;
GM_SnakeCameraWork GM_SnakeCamera;
SVECTOR DG_ZeroVector;
CONTROL *GM_PlayerControl;
OBJECT *GM_PlayerBody;
int GM_PlayerStatus, GM_GameOverTimer, GM_CurrentMap, GV_Time;
GV_PAD GV_PadData[4];
SVECTOR s19b_dword_800C3A48 = {0, 1435, -925, 0};
SVECTOR s19b_dword_800C3A50 = {180, -932, -340, 0};
int s19b_dword_800C3A58, s19b_dword_800C3A14, s19b_dword_800C3A18;
static int vr = 1;

/* Outside what is measured: shots, sounds, homing, rumble. */
int MgsVrEnabled(void) { return vr; }
void MgsVrM60MarkGunner(int tick, int half) { assert(tick == GV_Time && half == 1); }
int MgsVrM60TakeShots(void) { return 0; }
int MgsVrM60Barrel(MATRIX *out) { (void)out; return 0; }
void MgsVrM60ShotEffects(SVECTOR *at) { (void)at; }
void MgsVrAimSecond(int on) { (void)on; }
void *NewJeepBullet(MATRIX *world, int side, int mode, int mode2) { (void)world; (void)side; (void)mode; (void)mode2; return NULL; }
void MgsProbeEscapeShot(void) {}
void MgsProbeEscapeAim(int yaw, int locked) { (void)yaw; (void)locked; }
void GM_ActObject2(OBJECT *object) { (void)object; }
void GM_CheckShukanReverse(unsigned short *status) { (void)status; }
void GM_CheckShukanReverseAnalog(unsigned char *axis) { (void)axis; }
void *NewPadVibration(unsigned char *pattern, int port) { (void)pattern; (void)port; return NULL; }
void GM_GetHomingTarget2(MATRIX *world, int angle, int *yaw, int *pitch, int map, int distance, int range)
{
    (void)world; (void)angle; (void)map; (void)distance; (void)range;
    *yaw = -1;
    *pitch = 0;
}
int GV_VecLen3(SVECTOR *vec) { return (int)sqrt((double)vec->vx * vec->vx + vec->vy * vec->vy + vec->vz * vec->vz); }
void GV_AddVec3(SVECTOR *a, SVECTOR *b, SVECTOR *out)
{
    out->vx = a->vx + b->vx;
    out->vy = a->vy + b->vy;
    out->vz = a->vz + b->vz;
}
/* libgv/util.c with a fixed sequence. */
static unsigned seed;
int GV_RandS(int input)
{
    seed = seed * 214013u + 2531011u;
    return ((input * 2 - 1) & (int)(seed >> 16 & 0x7fff)) - input;
}

#include "jeep_ride_helpers.inc"
#include "../vendor/mgs/source/libgv/near.c"

/* The hit and bump animations: 5 ticks and 22 ticks of another action. */
void s19b_jlamp2_800D5484(Work *actor, int tick) { actor->field_928 = tick < 5 ? 1 : 0; }
void s19b_jlamp2_800D55E8(Work *actor, int tick) { actor->field_928 = tick < 22 ? 8 : 0; }

static Work work;
static TARGET target;
static CONTROL jeep;
static MATRIX jeep_world;
static struct { DG_OBJS header; DG_OBJ joints[8]; } body;
static DG_OBJS gun;

static void Start(void)
{
    memset(&work, 0, sizeof(work));
    memset(&target, 0, sizeof(target));
    memset(&jeep, 0, sizeof(jeep));
    memset(&body, 0, sizeof(body));
    memset(&Takabe_JeepSystem, 0, sizeof(Takabe_JeepSystem));
    work.root_ctrl = &jeep;
    work.root_mat = &jeep_world;
    work.body.objs = &body.header;
    work.weapon.objs = &gun;
    work.target = &target;
    GM_PlayerControl = &work.control;
    GM_PlayerBody = &work.body;
    GV_PadData[0].analog = 0;
    GV_PadData[0].status = 0;
    seed = 1;
    MgsVrRideReset();
}

/* The jeep's matrix as jeep_native.h builds it (yaw, pitch, half size). */
static void DriveJeep(int tick, int weave)
{
    VECTOR scale = {2048, 2048, 2048, 0};

    jeep.mov.vx = weave ? (short)(300.0 * sin(tick * 0.05)) : 0;
    jeep.mov.vy = 250;
    jeep.mov.vz = -200;
    jeep.rot.vy = (2048 + (weave ? (int)(120.0 * sin(tick * 0.04)) : 0)) & 4095;
    RotMatrixYXZ_gte(&jeep.rot, &jeep_world);
    RotMatrixX(weave ? (int)(20.0 * sin(tick * 0.11)) : 0, &jeep_world);
    ScaleMatrix(&jeep_world, &scale);
    jeep_world.t[0] = jeep.mov.vx;
    jeep_world.t[1] = jeep.mov.vy;
    jeep_world.t[2] = jeep.mov.vz;
    Takabe_JeepSystem.pos = (SVECTOR){0, 0, 400, 0};
}

/* One tick of s19b_jeep_sne_800D47F8's order; the breathing animation, then the gunner. */
static void Tick(int tick)
{
    MATRIX *world = &body.header.world;
    int action = work.field_928, sway = action ? 90 : 14;

    GV_Time = tick;
    work.body.height = 503 + (int)(sway * sin(tick * (action ? 1.1 : 0.13)));
    work.field_7E0.vx = (short)(sway * sin(tick * 0.17));
    work.field_7E0.vz = (short)(sway * cos(tick * 0.19));
    work.field_7E0.vy = work.body.height - 503;
    s19b_jlamp2_800D596C(&work);
    Takabe_JeepSystem.field_4C &= 0xFFFF0000;
    if (s19b_jlamp2_800D519C(&work) == 0 && work.field_918)
        ((void (*)(Work *, int))work.field_918)(&work, work.field_920);
    if (work.field_944) --work.field_944;
    ++work.field_920;
    /* The head as drawn: 1500 (half size: 750) over his feet. */
    body.joints[6].world = *world;
    body.joints[6].world.t[1] += 750 - work.body.height / 2;
}

typedef struct { double x, y, z, yaw; } View;

static View FromJeep(double x, double y, double z, int yaw)
{
    double angle = jeep.rot.vy * 6.283185307179586 / 4096.0, dx = x - jeep.mov.vx, dz = z - jeep.mov.vz;
    View view = {dx * cos(angle) - dz * sin(angle), y - jeep.mov.vy, dx * sin(angle) + dz * cos(angle), 0};
    int turn = (yaw - jeep.rot.vy) & 4095;

    view.yaw = (turn > 2048 ? turn - 4096 : turn) * 360.0 / 4096.0;
    return view;
}

static double Moved(View a, View b)
{
    return sqrt((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y) + (a.z - b.z) * (a.z - b.z));
}

static double Turned(View a, View b) { return fabs(remainder(a.yaw - b.yaw, 360.0)); }

/* A minute in the tunnel: weaving, a hit every 3 s and a bump against the wall every 4 s. */
static void TestRide(void)
{
    View old, seat, old_before = {0}, seat_before = {0};
    double old_move = 0, old_turn = 0, old_total = 0, seat_move = 0, seat_turn = 0;
    int eye[3], facing, scroll[3], tick;

    Start();
    for (tick = 1; tick <= 1800; ++tick)
    {
        DriveJeep(tick, 1);
        if (tick % 90 == 0) target.damaged |= TARGET_POWER;
        if (tick % 120 == 0) Takabe_JeepSystem.field_4C |= 2;
        Tick(tick);
        if (tick < 40)
            continue;
        assert(MgsVrRideSeat(tick, eye, &facing, scroll));
        assert(scroll[0] == 0 && scroll[1] == 0 && scroll[2] == 400);
        old = FromJeep(work.control.mov.vx, body.joints[6].world.t[1], work.control.mov.vz, GM_SnakeCamera.rotate2.vy);
        seat = FromJeep(eye[0], eye[1], eye[2], facing);
        if (tick > 40)
        {
            old_move = fmax(old_move, Moved(old, old_before));
            old_turn = fmax(old_turn, Turned(old, old_before));
            old_total = fmax(old_total, fabs(old.yaw));
            seat_move = fmax(seat_move, Moved(seat, seat_before));
            seat_turn = fmax(seat_turn, Turned(seat, seat_before));
            assert(seat.yaw == 0.0);
        }
        /* Where Snake stands at rest: aim, hands and body stay around him. */
        assert(fabs(seat.x - 90.0) < 4.0 && fabs(seat.z + 632.0) < 12.0);
        old_before = old;
        seat_before = seat;
    }
    printf("on the jeep, worst game frame: gunner's body %.1f units %.2f deg (up to %.0f deg off); seat %.1f units %.2f deg\n",
           old_move, old_turn, old_total, seat_move, seat_turn);
    assert(old_move > 40.0 && old_turn > 4.0 && old_total > 20.0); /* the reported jolts */
    /* What is left is the jeep's own pitch (tilting it moves the seat) and whole native units. */
    assert(seat_move < 6.0 && seat_turn == 0.0);
}

/* The intro places Snake facing ahead, then back at Liquid: at once, and it stays so. */
static void TestPlaced(void)
{
    int eye[3], facing, scroll[3], tick, seat_z = 0;

    Start();
    for (tick = 1; tick < 300; ++tick)
    {
        DriveJeep(tick, 0);
        if (tick == 60) Takabe_JeepSystem.field_4C |= 0x10000;
        if (tick == 100) Takabe_JeepSystem.field_4C = 0x20000;
        if (tick == 200) Takabe_JeepSystem.field_4C = 0;
        if (tick == 250) target.damaged |= TARGET_POWER;
        Tick(tick);
        if (tick < 5) continue;
        assert(MgsVrRideSeat(tick, eye, &facing, scroll));
        assert(facing == (tick < 100 ? 2048 : 0));
        if (tick == 99) seat_z = eye[2];
        /* On the other side of the gun, as his body is. */
        if (tick == 100) assert(abs(eye[2] - seat_z) == 340);
        if (tick == 200) assert(abs(eye[0] - work.control.mov.vx) < 12 && abs(eye[2] - work.control.mov.vz) < 12);
    }
    /* A new gunner (retry) starts over. */
    Start();
    assert(!MgsVrRideSeat(300, eye, &facing, scroll));
    for (tick = 300; tick < 310; ++tick) { DriveJeep(tick, 0); Tick(tick); }
    assert(MgsVrRideSeat(309, eye, &facing, scroll) && facing == 2048);
}

/* No seat off the jeep, before his head was drawn, and outside VR. */
static void TestNoSeat(void)
{
    int eye[3], facing, scroll[3], tick;

    Start();
    DriveJeep(1, 0);
    Tick(1);
    assert(!MgsVrRideSeat(1, eye, &facing, scroll));
    for (tick = 2; tick < 10; ++tick) { DriveJeep(tick, 0); Tick(tick); }
    assert(MgsVrRideSeat(9, eye, &facing, scroll) && MgsVrRideSeat(10, eye, &facing, scroll));
    assert(!MgsVrRideSeat(11, eye, &facing, scroll) && !MgsVrRideSeat(8, eye, &facing, scroll));
    Start();
    vr = 0;
    for (tick = 1; tick < 50; ++tick)
    {
        DriveJeep(tick, 1);
        Tick(tick);
        assert(!MgsVrRideSeat(tick, eye, &facing, scroll));
    }
    vr = 1;
}

/* The garage's jeep at full size and speed (props_jeep.c: up to 700 units a frame). */
static void TestGarage(void)
{
    static const int scroll[3] = {0, 0, 0};
    short matrix[3][3] = {{-4096, 0, 0}, {0, 4096, 0}, {0, 0, -4096}};
    int position[3] = {1000, 0, 0}, eye[3], facing, out[3], tick;

    MgsVrRideReset();
    for (tick = 1; tick <= 30; ++tick)
    {
        position[2] -= 700;
        MgsVrRideUpdate(tick, matrix, position, 2048, MGS_VR_RIDE_KEEP, 1, 503 + 1480 + tick % 3, scroll);
        if (tick < 6) continue;
        assert(MgsVrRideSeat(tick, eye, &facing, out));
        assert(eye[0] == 820 && eye[1] >= 503 + 1480 && eye[1] <= 503 + 1482 && eye[2] == position[2] + 1265);
        assert(facing == 2048 && out[2] == 0);
    }
}

int main(void)
{
    TestRide();
    TestPlaced();
    TestNoSeat();
    TestGarage();
    puts("PASS: mgs_vr_jeep_ride_test");
    return 0;
}
