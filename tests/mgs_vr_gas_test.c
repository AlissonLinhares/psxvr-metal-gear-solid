/*
 * Poison gas in the headset (takabe/gas_efct.c). After the last PAL key the script of s16d
 * (ea54.g, proc 0c68) sends ON with speed 100 to the gas effect "ガス". The game draws it as an
 * additive ring on the flat picture only, so the headset showed a clean room. This runs the real
 * actor with that script's values and checks that the headset is given the ring's own colours,
 * and that the other rings of the same actor (dark or glowing picture edges) send nothing.
 */
#include "mgs_native.h"
#undef fprintf
#include "libgv/libgv.h"
#include "libdg/libdg.h"
#include "libgcl/libgcl.h"
#include "game/game.h"
#include "mgs_vr.h"
#include "strcode.h"
#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define GAS_NAME 0x45ae /* "ガス" */

int      GV_PauseLevel, GV_Clock, GV_Time, GM_CurrentMap;
int      GM_GameStatus;
DG_CHANL DG_Chanls[3];
SVECTOR  DG_ZeroVector;
MATRIX   DG_ZeroMatrix;

/* The script line of one effect: -c middle rim, -w, -b, -r, -s, -a, -f (-1 = not given). */
typedef struct { short colors[2][3]; int w, b, r, s; } Script;
static const Script *script;
static int           next_color;
static int           message = -1, message_speed;

char *GCL_GetOption(char c) { next_color = 0; return c == 'c' ? (char *)"c" : NULL; }
char *GCL_NextStr(void) { return (char *)script->colors[next_color++]; }
int   GCL_StrToSV(char *ptr, short *vec) { memcpy(vec, ptr, 3 * sizeof(short)); return 0; }
int   THING_Gcl_GetIntDefault(char param, int def)
{
    int value = param == 'w' ? script->w : param == 'b' ? script->b : param == 'r' ? script->r :
                param == 's' ? script->s : -1;
    return value < 0 ? def : value;
}
int THING_Gcl_GetInt(char param) { return THING_Gcl_GetIntDefault(param, 0); }

int THING_Msg_CheckMessage(unsigned short name, int count, unsigned short *hashes)
{
    int found = message;

    assert(name == GAS_NAME && count == 2 && hashes[0] == HASH_ON2 && hashes[1] == HASH_OFF2);
    message = -1;
    return found;
}
int THING_Msg_GetResult(void) { return message_speed; }

/* libgv: one step from a value to another. */
int GV_NearSpeed(int from, int to, int speed)
{
    if (from < to)
        return from + speed > to ? to : from + speed;
    return from - speed < to ? to : from - speed;
}

static void *act_fn;
void *GV_Malloc(int size) { return calloc(1, (size_t)size); }
void  GV_DelayedFree(void *ptr) { free(ptr); }
void *GV_NewActor(int level, int size) { (void)level; return calloc(1, (size_t)size); }
void  GV_SetNamedActor(void *actor, void *act, void *die, const char *name) { (void)actor; (void)die; (void)name; act_fn = act; }
void  GV_DestroyActor(void *actor) { (void)actor; }
int   MgsVideoHalfWidth(void) { return 160; }
int   rsin(int a) { (void)a; return 0; }
int   rcos(int a) { (void)a; return 4096; }

/* The GTE's "light matrix * vector 0", all this actor uses. */
static MATRIX  light;
static SVECTOR vector0;
void SetLightMatrix(MATRIX *m) { light = *m; }
void Psyz_GteLdv0(SVECTOR *v) { vector0 = *v; }
#undef Psyz_GteCommand
void Psyz_GteCommand(unsigned int cmd) { assert(cmd == 0x004a6412); }
unsigned int Psyz_GteDataRead(unsigned reg)
{
    int row = (int)reg - 9;

    assert(row >= 0 && row < 3);
    return (unsigned)((light.m[row][0] * vector0.vx + light.m[row][1] * vector0.vy + light.m[row][2] * vector0.vz) >> 12);
}
void Psyz_GteDataWrite(unsigned reg, unsigned int value) { (void)reg; (void)value; }
void Psyz_GteCtrlWrite(unsigned reg, unsigned int value) { (void)reg; (void)value; }

#include "takabe/gas_efct.c"

static OT_TYPE ordering_table[2];

static Work *Start(const Script *line)
{
    Work *work;

    script = line;
    message = -1;
    work = NewGasEffectSet(GAS_NAME, 1, 0, NULL);
    assert(work && act_fn == (void *)GasEffectAct_800C4BBC);
    return work;
}

/* One game tick; returns whether the headset has gas and its colours. */
static int Tick(Work *work, unsigned gas[2])
{
    GV_Time++;
    memset(ordering_table, 0, sizeof(ordering_table));
    DG_Chanls[1].ot[GV_Clock] = &ordering_table[1];
    GasEffectAct_800C4BBC(work);
    gas[0] = gas[1] = 0;
    return MgsVrGetGas(gas, GV_Time);
}

static void Send(int which, int speed) { message = which; message_speed = speed; }

/* The headset colours are the ones of the ring in this frame's flat picture. */
static void ExpectRing(const Work *work, const unsigned gas[2])
{
    const POLY_G4 *ring = work->prims->poly[GV_Clock];

    assert(gas[0] == (ring->r0 | ring->g0 << 8 | ring->b0 << 16 | 1u << 24));
    assert(gas[1] == (ring->r2 | ring->g2 << 8 | ring->b2 << 16));
}

int main(void)
{
    /* s16d: chara 5a50 "ガス" -c 128 128 2 160 160 0 -w 200 */
    static const Script pal_room = {{{128, 128, 2}, {160, 160, 0}}, 200, -1, -1, -1};
    /* s02a: dark picture edge (subtractive); s14e: blue glow at the edge, black in the middle. */
    static const Script dark_edge = {{{0, 0, 0}, {64, 64, 64}}, 0, 2, 32, 4096};
    static const Script blue_edge = {{{0, 0, 0}, {128, 128, 150}}, 0, 1, 0, 4096};
    unsigned gas[2], last = 0;
    Work    *work;
    int      tick;

    MgsVrConfigure(1);
    work = Start(&pal_room);
    /* Before the last key: no gas. */
    for (tick = 0; tick < 5; tick++)
        assert(!Tick(work, gas));

    /* Last PAL key: it fades in over 41 ticks, growing, up to the script's colours. */
    Send(0, 100);
    for (tick = 0; tick < 41; tick++)
    {
        assert(Tick(work, gas));
        ExpectRing(work, gas);
        assert((gas[1] & 0xff) >= last);
        last = gas[1] & 0xff;
    }
    assert(gas[0] == (128u | 128u << 8 | 2u << 16 | 1u << 24));
    assert(gas[1] == (160u | 160u << 8));
    /* It stays while the room is full of gas. */
    for (tick = 0; tick < 100; tick++)
        assert(Tick(work, gas) && (gas[1] & 0xff) == 160);

    /* Thermal goggles hide it, as on the flat picture. */
    GM_GameStatus |= STATE_THERMG;
    Tick(work, gas);
    assert(!Tick(work, gas));
    GM_GameStatus &= ~STATE_THERMG;
    assert(Tick(work, gas));

    /* The door opens: OFF fades it out, then nothing is left over the eyes. */
    Send(1, 1510);
    for (tick = 0; tick < 5; tick++)
        Tick(work, gas);
    assert(!Tick(work, gas));

    /* The other uses of the actor are not gas. */
    work = Start(&dark_edge);
    Send(0, 4096);
    for (tick = 0; tick < 10; tick++)
        assert(!Tick(work, gas));
    assert(work->f40 != 0);
    work = Start(&blue_edge);
    Send(0, 4096);
    for (tick = 0; tick < 10; tick++)
        assert(!Tick(work, gas));

    /* Without VR nothing is sent; the flat ring is still drawn. */
    MgsVrConfigure(0);
    work = Start(&pal_room);
    Send(0, 4096);
    for (tick = 0; tick < 3; tick++)
        assert(!Tick(work, gas));
    assert(work->prims->poly[GV_Clock][0].r2 == 160);

    puts("VR gas: the last PAL key's gas reaches the headset with the flat ring's colours.");
    return 0;
}
