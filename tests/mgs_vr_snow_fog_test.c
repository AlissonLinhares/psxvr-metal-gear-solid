/*
 * VR stage fog (takabe/fog.c): switching the original fog off (the headset draws a light one)
 * must change the snowfield (s12a Sniper Wolf, s12b, s12c) only. Every other fog stage, and
 * the game without VR, keeps the original fog exactly:
 * the same fog scale from the zoom, the same fog table, and no fog sent to the headset.
 */
#include "mgs_native.h"
#undef fprintf
#include "libgv/libgv.h"
#include "libdg/libdg.h"
#include "game/game.h"
#include "mgs_vr.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

GM_CameraSystemWork GM_Camera;
int                 GM_CurrentMap;

static char  stage[8] = "s12a";
static int   gcl_s = 50, gcl_e = 50;
static int   table_scale = -1;
static short table_full[512];
short       *s12c_800DAA40 = table_full;        /* all zeros: no fog */
static short ramp[512];
short       *s12c_800DAA44 = ramp + 256;        /* the fog ramp (built by s12c_800D497C) */
short       *s12c_800DAA4C;                     /* fog table in use: ramp - scale */
static DG_CHANLFUNC chanl[8];
static unsigned char actor_memory[256];
static void *act_fn, *die_fn;

char *GM_GetArea(int flag) { (void)flag; return stage; }
int THING_Gcl_GetIntDefault(char param, int def) { return param == 's' ? gcl_s : param == 'e' ? gcl_e : def; }
int THING_Gcl_GetInt(char param) { (void)param; return 0; }
extern int s12c_800DA42C; /* fog width, defined by fog.c, set by the real table builder */
void s12c_800D497C(int start, int width) { (void)start; s12c_800DA42C = width; }
void s12c_800D4AB4(int scale) { table_scale = scale; s12c_800DAA4C = s12c_800DAA44 - scale; }
void FogSortChanl_800D4E98(DG_CHANL *c, int i) { (void)c; (void)i; }
void FogBoundChanl_800D5500(DG_CHANL *c, int i) { (void)c; (void)i; }
void FogTransChanl_800D63B0(DG_CHANL *c, int i) { (void)c; (void)i; }
void FogShadeChanl_800D6A04(DG_CHANL *c, int i) { (void)c; (void)i; }
DG_CHANLFUNC DG_SetChanlSystemUnits(int num, DG_CHANLFUNC addr) { DG_CHANLFUNC old = chanl[num]; chanl[num] = addr; return old; }
void *GV_NewActor(int level, int size) { (void)level; assert(size <= (int)sizeof(actor_memory)); memset(actor_memory, 0, sizeof(actor_memory)); return actor_memory; }
void GV_SetNamedActor(void *actor, void *act, void *die, const char *name) { (void)actor; (void)name; act_fn = act; die_fn = die; }
void GV_DestroyActor(void *actor) { (void)actor; }

#include "takabe/fog.c"

/* One frame of the fog actor in `where`, with VR on or off, at the given camera zoom. */
static Work *Frame(const char *where, int vr, int zoom)
{
    Work *work;

    snprintf(stage, sizeof(stage), "%s", where);
    MgsVrConfigure(vr);
    GM_Camera.zoom = zoom;
    table_scale = -1;
    work = NewFog(1, 1);
    assert(work && act_fn == (void *)Act && die_fn == (void *)Die);
    Act(work);
    return work;
}

/* The original fog: scale from the zoom, the ramp table, nothing for the headset. */
static void ExpectOriginal(const char *where, int vr, int zoom)
{
    Work *work = Frame(where, vr, zoom);
    int   scale = gcl_s + (255 - gcl_s) * (zoom - 360) / 3640;

    if (table_scale != scale || s12c_800DAA4C != s12c_800DAA44 - scale || MgsVrSnowFog || MgsVrGetFog() != 0) {
        fprintf(stderr, "%s (VR %d, zoom %d): fog changed from the original\n", where, vr, zoom);
        assert(0);
    }
    Die(work);
}

int main(void)
{
    static const char *other_fog_stages[] = {"s11c", "s14e", "s19b", "s19br"};
    static const char *snowfield[] = {"s12a", "s12b", "s12c"};
    static const int   zooms[] = {320, 900, 3000, 3600};
    unsigned           i, z;
    Work              *work;

    /* Every other fog stage, with or without VR, and the snowfield without VR: unchanged. */
    for (i = 0; i < sizeof(other_fog_stages) / sizeof(other_fog_stages[0]); ++i)
        for (z = 0; z < sizeof(zooms) / sizeof(zooms[0]); ++z) {
            ExpectOriginal(other_fog_stages[i], 1, zooms[z]);
            ExpectOriginal(other_fog_stages[i], 0, zooms[z]);
        }
    for (i = 0; i < sizeof(snowfield) / sizeof(snowfield[0]); ++i)
        for (z = 0; z < sizeof(zooms) / sizeof(zooms[0]); ++z)
            ExpectOriginal(snowfield[i], 0, zooms[z]);

    /* Every snowfield part in VR (s12b and s12c follow Wolf's death): original fog off. */
    for (i = 0; i < sizeof(snowfield) / sizeof(snowfield[0]); ++i)
        for (z = 0; z < sizeof(zooms) / sizeof(zooms[0]); ++z) {
            work = Frame(snowfield[i], 1, zooms[z]);
            assert(MgsVrSnowFog && s12c_800DAA4C == s12c_800DAA40 && MgsVrGetFog() != 0);
            Die(work);
        }

    /* Snowfield in VR: original fog off (zero table), "fog on" goes to the headset. */
    gcl_s = 40;
    gcl_e = 70;
    work = Frame("s12a", 1, 320);
    assert(MgsVrSnowFog == 1);
    assert(s12c_800DAA4C == s12c_800DAA40);
    assert(MgsVrGetFog() == (40u | 70u << 8 | 1u << 16));
    /* The scope zoom does not bring the original fog back. */
    GM_Camera.zoom = 3000;
    Act(work);
    assert(MgsVrGetFog() == (40u | 70u << 8 | 1u << 16) && s12c_800DAA4C == s12c_800DAA40);
    /* The fog actor ends (stage left): nothing left switched on. */
    Die(work);
    assert(!MgsVrSnowFog && MgsVrGetFog() == 0);

    /* Another fog stage while the actor lives: back to the original. */
    work = Frame("s12a", 1, 320);
    assert(MgsVrSnowFog);
    snprintf(stage, sizeof(stage), "%s", "s14e");
    Act(work);
    assert(!MgsVrSnowFog && s12c_800DAA4C == s12c_800DAA44 - table_scale);
    Die(work);

    /* VR fog packing: clamped to the table, width 0 means no fog. */
    MgsVrSetFog(-5, 300);
    assert(MgsVrGetFog() == (0u | 255u << 8 | 1u << 16));
    MgsVrSetFog(100, 0);
    assert(MgsVrGetFog() == 0);

    puts("VR snowfield fog changes only s12a-s12c in VR; other stages keep the original fog.");
    return 0;
}
