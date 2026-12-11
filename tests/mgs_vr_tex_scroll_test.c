/*
 * VR scrolling wall textures (takabe/tex_scrl.c). The cargo elevator fight (s14e) keeps the
 * platform still and rotates the shaft wall textures in VRAM, so the walls seem to rise. The
 * headset draws prepared textures, not VRAM, so the rotation is sent and repeated in the
 * shader (reference_packet.gdshaderinc scrolled_uv). This runs the real actor on a simulated
 * VRAM, executes its moves in ordering-table order and checks that the offsets sent describe
 * the VRAM exactly: row r shows the original row (r + offset) mod rows, the last row stays.
 * Without VR nothing is sent and the actor draws the same moves.
 */
#include "mgs_native.h"
#undef fprintf
#include "libgv/libgv.h"
#include "libdg/libdg.h"
#include "libgcl/libgcl.h"
#include "mgs_vr.h"
#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int      GV_PauseLevel;
int      GV_Clock;
DG_CHANL DG_Chanls[3];

/* Synthetic textures in their own VRAM rows (no game data): the five shaft walls of the
 * cargo elevator script (ids from ea54.g) and the spare template "scrl_tmp". */
#define TEXTURES 5
static const int texture_ids[TEXTURES] = {0x0b2c, 0x5e74, 0x5e75, 0x6e6a, 0x6e6b};
static DG_TEX    textures[TEXTURES + 1];
static int       template_id;
static int       next_str;
static int       pending_speed = -1;
static unsigned short vram[512][1024];
static unsigned short original[TEXTURES][256][64];

static struct
{
    void *prim;
    RECT  rect;
    int   x, y;
} moves[64];
static int move_count;

static void *act_fn, *die_fn;

int GV_StrCode(const char *string)
{
    unsigned short id = 0;
    unsigned char  c;

    while ((c = (unsigned char)*string++))
    {
        id = (unsigned short)((id << 5) | (id >> 11));
        id = (unsigned short)(id + c);
    }
    return id;
}

int THING_Gcl_GetIntDefault(char param, int def) { return param == 'n' ? TEXTURES : param == 's' ? 1 : def; }
unsigned short THING_Gcl_GetShortDefault(char param, unsigned short def) { (void)param; return def; }
int THING_Msg_CheckMessage(unsigned short name, int count, unsigned short *hashes) { (void)name; (void)count; (void)hashes; return -1; }
char *GCL_GetOption(char c) { return c == 't' ? (char *)"t" : NULL; }
char *GCL_NextStr(void) { return (char *)&texture_ids[next_str++]; }
int GCL_StrToInt(char *ptr) { return *(const int *)ptr; }

DG_TEX *DG_GetTexture(int id)
{
    int i;

    for (i = 0; i <= TEXTURES; i++)
        if (textures[i].id == id)
            return &textures[i];
    return NULL;
}

int GV_ReceiveMessage(int address, GV_MSG **msg_ptr)
{
    static GV_MSG msg;

    (void)address;
    if (pending_speed < 0)
        return 0;
    msg.message[0] = (unsigned short)pending_speed;
    pending_speed = -1;
    *msg_ptr = &msg;
    return 1;
}

void *GV_Malloc(int size) { return calloc(1, (size_t)size); }
void  GV_DelayedFree(void *ptr) { free(ptr); }
void *GV_NewActor(int level, int size) { (void)level; return calloc(1, (size_t)size); }
void  GV_SetNamedActor(void *actor, void *act, void *die, const char *name) { (void)actor; (void)name; act_fn = act; die_fn = die; }
void  GV_DestroyActor(void *actor) { (void)actor; }
void  SetDrawStp(DR_STP *p, int pbw) { memset(p, 0, sizeof(*p)); (void)pbw; }

void SetDrawMove(DR_MOVE *p, RECT *rect, int x, int y)
{
    memset(p, 0, sizeof(*p));
    assert(move_count < 64);
    moves[move_count].prim = p;
    moves[move_count].rect = *rect;
    moves[move_count].x = x;
    moves[move_count].y = y;
    move_count++;
}

#include "takabe/tex_scrl.c"

/* VRAM rectangle copy, as the GPU does a DR_MOVE (source read before the destination). */
static void Execute(const RECT *rect, int x, int y)
{
    static unsigned short copy[512][1024];
    int r, c;

    for (r = 0; r < rect->h; r++)
        for (c = 0; c < rect->w; c++)
            copy[r][c] = vram[rect->y + r][rect->x + c];
    for (r = 0; r < rect->h; r++)
        for (c = 0; c < rect->w; c++)
            vram[y + r][x + c] = copy[r][c];
}

/* One frame: the actor, then its ordering table drawn from the head, as the GPU does. */
static void Frame(Work *work)
{
    OT_TYPE  head = {0};
    P_TAG   *prim;
    int      i;

    DG_Chanls[2].ot[GV_Clock] = &head;
    move_count = 0;
    Act(work);
    for (prim = (P_TAG *)(uintptr_t)head.tag; prim != NULL; prim = (P_TAG *)(uintptr_t)prim->addr)
        for (i = 0; i < move_count; i++)
            if (moves[i].prim == prim)
                Execute(&moves[i].rect, moves[i].x, moves[i].y);
}

static Work *Start(int vr)
{
    int   i, r, c;
    Work *work;

    MgsVrConfigure(vr);
    memset(vram, 0, sizeof(vram));
    for (i = 0; i < TEXTURES; i++)
    {
        /* 4-bit textures 64 x (h + 1) at page x 64 * (i + 1); heights differ. */
        textures[i].id = (unsigned short)texture_ids[i];
        textures[i].tpage = (unsigned short)(i + 1);
        textures[i].off_x = 0;
        textures[i].off_y = 0;
        textures[i].w = 63;
        textures[i].h = (unsigned char)(i == 1 ? 31 : i == 3 ? 127 : 63);
        for (r = 0; r <= textures[i].h; r++)
            for (c = 0; c <= textures[i].w / 4; c++)
            {
                original[i][r][c] = (unsigned short)(i << 12 | r << 4 | c);
                vram[r][(i + 1) * 64 + c] = original[i][r][c];
            }
    }
    template_id = GV_StrCode("scrl_tmp");
    textures[TEXTURES].id = (unsigned short)template_id;
    textures[TEXTURES].tpage = 1 | 1 << 4; /* y 256 */
    textures[TEXTURES].w = 63;
    textures[TEXTURES].h = 63;
    next_str = 0;
    work = NewTexScroll(1, 1);
    assert(work && act_fn == (void *)Act && die_fn == (void *)Die);
    return work;
}

/* The offsets sent describe the VRAM: every texture row, for each sent slot. */
static void ExpectSent(void)
{
    unsigned slots[MGS_VR_TEX_SCROLLS];
    int      i, s, r, c, rows, offset, found;

    MgsVrGetTexScroll(slots);
    for (i = 0; i < TEXTURES; i++)
    {
        found = 0;
        for (s = 0; s < MGS_VR_TEX_SCROLLS; s++)
        {
            if ((slots[s] & 0xffff) != (unsigned)texture_ids[i])
                continue;
            found = 1;
            offset = (int)(slots[s] >> 16 & 0xff);
            rows = (int)(slots[s] >> 24);
            assert(rows == textures[i].h && offset < rows);
            for (r = 0; r <= rows; r++)
                for (c = 0; c <= textures[i].w / 4; c++)
                {
                    int source = r < rows ? (r + offset) % rows : r;
                    if (vram[r][(i + 1) * 64 + c] != original[i][source][c])
                    {
                        fprintf(stderr, "texture %04x row %d: VRAM differs from offset %d\n", texture_ids[i], r, offset);
                        assert(0);
                    }
                }
        }
        assert(found);
    }
}

int main(void)
{
    unsigned slots[MGS_VR_TEX_SCROLLS];
    static unsigned short before[512][1024];
    Work    *work;
    int      frame, s;

    /* VR: speed 1 for longer than every texture's period, then backwards, then fast. */
    work = Start(1);
    for (frame = 0; frame < 300; frame++)
    {
        Frame(work);
        ExpectSent();
    }
    pending_speed = 0x1ff & -3;
    for (frame = 0; frame < 70; frame++)
    {
        Frame(work);
        ExpectSent();
    }
    pending_speed = 7;
    for (frame = 0; frame < 70; frame++)
    {
        Frame(work);
        ExpectSent();
    }
    /* Paused: VRAM and the offsets stay. */
    GV_PauseLevel = 1;
    memcpy(before, vram, sizeof(vram));
    Frame(work);
    assert(memcmp(before, vram, sizeof(vram)) == 0);
    ExpectSent();
    GV_PauseLevel = 0;
    /* The actor ends with the stage: nothing left for the headset. */
    Die(work);
    MgsVrGetTexScroll(slots);
    for (s = 0; s < MGS_VR_TEX_SCROLLS; s++)
        assert(slots[s] == 0);

    /* Without VR: the same VRAM moves, nothing sent. */
    work = Start(0);
    for (frame = 0; frame < 100; frame++)
        Frame(work);
    MgsVrGetTexScroll(slots);
    for (s = 0; s < MGS_VR_TEX_SCROLLS; s++)
        assert(slots[s] == 0);
    assert(vram[0][64] == original[0][100 % 63][0]);
    Die(work);

    puts("VR scrolling wall textures: the offsets sent match the VRAM rotation of tex_scrl.c.");
    return 0;
}
