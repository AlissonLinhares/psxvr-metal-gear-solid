#include "mgs_native.h"
#include "mgs_godot_scene.h"
#include "mgs_vr.h"
#include "libdg/libdg.h"
#include <assert.h>
#include <math.h>
#include <stddef.h>
#include <stdio.h>
#include <string.h>

int DG_CurrentGroupID = 1;
static DG_TEX texture = {.id = 42, .w = 63, .h = 63};
static DG_TEX shadow_texture = {.id = 900, .tpage = 2 << 5, .w = 63, .h = 31};
DG_TEX *DG_GetTexture(int id) { assert(id == 42 || id == 43 || id == 900); return id == 900 ? &shadow_texture : &texture; }
int GV_StrCode(const char *name) { (void)name; return 900; }
/* Original look (scene side): off unless a check turns it on. */
static int original_look;
static DG_OBJS *shadow_objects;
int MgsGodotOriginalLook(void) { return original_look; }
int MgsGodotRetainObjects(const DG_OBJS *objects) { return !(objects->flag & DG_FLAG_INVISIBLE); }
int MgsGodotShadowModelPart(DG_OBJS *objects, int part) { return objects == shadow_objects && part == 0; }
static DG_OBJS *beam_objects;
unsigned MgsGodotGeneratedKind(const DG_OBJS *objects) { return objects == beam_objects ? MGS_GODOT_GENERATED_BEAM : 0; }
int MgsGodotLegacyShadowPacket(const void *packet, int type) { (void)type; return ((const POLY_FT4 *)packet)->code == 0x2f; }

/* VR (mgs_vr.c, mgs_first_person.c, libdg texture table): off unless a check turns it on. */
static int vr_enabled;
static const void *vr_hidden_root;
DG_TEX TexSets[DG_MAX_TEXTURES];
int MgsVrEnabled(void) { return vr_enabled; }
void MgsVrGetView(unsigned *flags, int eye[3], int facing[2]) { (void)eye; (void)facing; *flags = vr_enabled ? MGS_VR_VIEW_GAMEPLAY : 0; }
int MgsFirstPersonHidesMatrix(const void *root) { return root && root == vr_hidden_root; }

static float ReadFloat(const unsigned char *data, unsigned offset)
{
    float value;
    memcpy(&value, data + offset, sizeof(value));
    return value;
}

static void CheckRipple(void)
{
    unsigned char data[4 + 8 * 196];
    POLY_FT4 packets[8] = {{0}};
    SVECTOR points[32] = {{0}};
    DG_PRIM prim = {0};
    prim.type = DG_PRIM_POLY_FT4;
    prim.prim_count = 8;
    prim.pos = points;
    prim.psize = sizeof(POLY_FT4);
    prim.voffset = offsetof(POLY_FT4, x0);
    prim.vstep = 8;
    prim.packs[0] = packets;
    prim.world.m[0][0] = prim.world.m[1][1] = prim.world.m[2][2] = 4096;
    DG_OBJS *queue[] = {(DG_OBJS *)&prim};
    DG_CHANL channel = {0};
    channel.queue = queue;
    channel.queue_size = 1;
    channel.eye_inv = prim.world;
    for (int face = 0; face < 8; ++face) packets[face].code = 0x2e;
    MgsGodotRegisterRipple(&prim, 42);
    assert(MgsGodotAppendEffects(&channel, 0, data, sizeof(data)) == sizeof(data));
    assert(data[0] == 8);
    for (int face = 0; face < 8; ++face)
        assert(((unsigned)ReadFloat(data, 44 + face * 196) & 64) != 0);
    prim.type |= DG_PRIM_INVISIBLE;
    assert(MgsGodotAppendEffects(&channel, 0, data, sizeof(data)) == 4);
    MgsGodotRemoveEffect(&prim);
}

static void CheckSnow(void)
{
    unsigned char data[512];
    TILE packets[2] = {{0}};
    SVECTOR position = {1000, 2000, 3000, 0};
    DG_PRIM prim = {0};
    prim.type = DG_PRIM_TILE | DG_PRIM_RECTANGLE;
    prim.prim_count = 1;
    prim.pos = &position;
    prim.psize = sizeof(TILE);
    prim.packs[0] = &packets[0];
    prim.packs[1] = &packets[1];
    prim.world.m[0][0] = prim.world.m[1][1] = prim.world.m[2][2] = 4096;
    prim.world.t[0] = 2000;
    DG_OBJS *queue[] = {(DG_OBJS *)&prim};
    DG_CHANL channel = {0};
    channel.queue = queue;
    channel.queue_size = 1;
    channel.eye_inv.m[0][0] = channel.eye_inv.m[1][1] = channel.eye_inv.m[2][2] = 4096;
    assert(!MgsGodotOwnsEffect(&prim, 0, packets));
    MgsGodotRegisterEffect(&prim, MGS_GODOT_EFFECT_SNOW, 0, 1);
    for (int buffer = 0; buffer < 2; ++buffer) {
        packets[buffer].r0 = 51;
        packets[buffer].g0 = 102;
        packets[buffer].b0 = 204;
        packets[buffer].w = buffer + 1;
        packets[buffer].h = 2;
        packets[buffer].x0 = 32767;
        assert(MgsGodotAppendEffects(&channel, buffer, data, sizeof(data)) == 200);
        uint32_t identity;
        memcpy(&identity, data + 4, 4);
        assert(identity == MGS_GODOT_EFFECT_SNOW);
        for (int corner = 0; corner < 4; ++corner) {
            const unsigned start = 8 + corner * 48;
            assert(ReadFloat(data, start) == 3 && ReadFloat(data, start + 4) == -2);
            assert(ReadFloat(data, start + 8) == -3 && ReadFloat(data, start + 12) == 0);
            assert(fabsf(ReadFloat(data, start + 24) - 0.2f) < 0.00001f);
            assert(fabsf(ReadFloat(data, start + 28) - 0.4f) < 0.00001f);
            assert(fabsf(ReadFloat(data, start + 32) - 0.8f) < 0.00001f);
            assert(ReadFloat(data, start + 40) == (corner & 1 ? buffer + 1 : 0));
            assert(ReadFloat(data, start + 44) == (corner & 2 ? -2 : 0));
        }
    }
    for (unsigned flag = DG_PRIM_ON_CAMERA; flag <= DG_PRIM_FREEPACKS; flag <<= 1) {
        if (!(flag & (DG_PRIM_ON_CAMERA | DG_PRIM_SORTONLY | DG_PRIM_FREEPACKS))) continue;
        prim.type |= flag;
        assert(!MgsGodotOwnsEffect(&prim, 0, packets));
        prim.type &= ~flag;
    }
    MgsGodotRemoveEffect(&prim);
    assert(!MgsGodotOwnsEffect(&prim, 0, packets));
}

static void CheckLamp(DG_CHANL *channel, DG_PRIM *prim)
{
    unsigned char data[512];
    POLY_FT4 *packets = prim->packs[0];
    prim->type |= DG_PRIM_ONESIDE;
    for (int face = 0; face < 2; ++face) {
        packets[face].code = 0x2f;
        packets[face].tpage = 1 << 5;
        packets[face].r0 = 0;
    }
    MgsGodotRegisterLamp(prim, 42);
    assert(MgsGodotAppendEffects(channel, 0, data, sizeof(data)) == 396);
    assert(ReadFloat(data, 32) == 1 && ReadFloat(data, 36) == 1 && ReadFloat(data, 40) == 1);
    assert(ReadFloat(data, 44) == (2 | 8 | 16));
    assert(ReadFloat(data, 240) == (2 | 8 | 16));
    /* The elevator's floor display and the door signs lie in the wall: a step towards the eye,
       only in VR and never for a lamp the game pushes back. */
    prim->raise = 250;
    assert(MgsGodotAppendEffects(channel, 0, data, sizeof(data)) == 396);
    assert(ReadFloat(data, 20) == 0 && ReadFloat(data, 216) == 0);
    vr_enabled = 1;
    assert(MgsGodotAppendEffects(channel, 0, data, sizeof(data)) == 396);
    for (int corner = 0; corner < 4; ++corner)
        assert(ReadFloat(data, 20 + corner * 48) == 0.002f && ReadFloat(data, 216 + corner * 48) == 0.002f);
    prim->raise = 0;
    assert(MgsGodotAppendEffects(channel, 0, data, sizeof(data)) == 396 && ReadFloat(data, 20) == 0.002f);
    prim->raise = -100;
    assert(MgsGodotAppendEffects(channel, 0, data, sizeof(data)) == 396 && ReadFloat(data, 20) == 0);
    prim->raise = 250;
    prim->type &= ~DG_PRIM_ONESIDE;
    MgsGodotRegisterLamp(prim, 42);
    assert(MgsGodotAppendEffects(channel, 0, data, sizeof(data)) == 396 && ReadFloat(data, 20) == 0);
    prim->raise = 0;
    vr_enabled = 0;
    packets[0].code = 0x2e;
    packets[0].r0 = 64;
    packets[0].u0 = 16;
    MgsGodotRegisterLamp(prim, 43);
    assert(MgsGodotAppendEffects(channel, 0, data, sizeof(data)) == 396);
    assert(data[0] == 2 && data[4] == 43 && data[200] == 43);
    assert(ReadFloat(data, 32) == 0.5f && ReadFloat(data, 44) == (2 | 8));
    assert(ReadFloat(data, 24) == 16.5f / 64);
    prim->type |= DG_PRIM_INVISIBLE;
    assert(MgsGodotAppendEffects(channel, 0, data, sizeof(data)) == 4);
    prim->type &= ~DG_PRIM_INVISIBLE;
    packets[0].tpage = 2 << 5;
    assert(!MgsGodotOwnsEffect(prim, 0, packets));
    MgsGodotRemoveEffect(prim);
    assert(MgsGodotAppendEffects(channel, 0, data, sizeof(data)) == 4);
}

static void CheckBeam(void)
{
    unsigned char data[512];
    SVECTOR points[4] = {{-1000, 0, 2000}, {1000, 0, 2000}, {0, 0, 3000}, {0, 0, 3000}};
    POLY_GT4 packets[2] = {{0}};
    DG_PRIM prim = {.type = DG_PRIM_LINE_GT2, .prim_count = 2, .pos = points,
                    .psize = sizeof(POLY_GT4), .voffset = offsetof(POLY_GT4, x0), .vstep = 12};
    prim.world.m[0][0] = prim.world.m[1][1] = prim.world.m[2][2] = 4096;
    prim.world.t[0] = 1000;
    prim.packs[0] = packets;
    DG_OBJS *queue[] = {(DG_OBJS *)&prim};
    DG_CHANL channel = {.queue = queue, .queue_size = 1};
    channel.eye_inv.m[0][0] = channel.eye_inv.m[1][1] = channel.eye_inv.m[2][2] = 4096;
    packets[0].code = packets[1].code = 0x3e;
    packets[0].tpage = packets[1].tpage = 1 << 5;
    packets[0].r0 = packets[0].r2 = 128;
    packets[0].r1 = packets[0].r3 = 32;
    packets[0].u0 = packets[0].u2 = 4;
    packets[0].u1 = packets[0].u3 = 11;
    packets[0].v0 = packets[0].v1 = packets[0].v2 = packets[0].v3 = 17;
    assert(!MgsGodotOwnsEffect(&prim, 0, packets));
    MgsGodotRegisterBeam(&prim, 42);
    assert(MgsGodotAppendEffects(&channel, 0, data, sizeof(data)) == 396);
    for (int corner = 0; corner < 4; ++corner) {
        const unsigned start = 8 + corner * 48;
        assert(ReadFloat(data, start) == (corner & 1 ? 2 : 0));
        assert(ReadFloat(data, start + 8) == -2);
        assert(ReadFloat(data, start + 24) == (corner & 1 ? 0.25f : 1));
        assert(ReadFloat(data, start + 28) == 0 && ReadFloat(data, start + 32) == 0);
        assert(ReadFloat(data, start + 16) == (corner & 1 ? 11.5f : 4.5f) / 64);
        assert(ReadFloat(data, start + 20) == 17.5f / 64);
        assert(ReadFloat(data, start + 36) == (2 | 8 | 32));
        assert(ReadFloat(data, start + 196) == 1);
    }
    packets[0].x0 = -32768;
    packets[0].y0 = 32767;
    packets[0].r0 = packets[0].r1 = packets[0].r2 = packets[0].r3 = 0;
    assert(MgsGodotAppendEffects(&channel, 0, data, sizeof(data)) == 396);
    assert(ReadFloat(data, 8) == 0 && ReadFloat(data, 32) == 0);
    packets[0].tpage = 2 << 5;
    assert(!MgsGodotOwnsEffect(&prim, 0, packets));
    MgsGodotRemoveEffect(&prim);
    assert(!MgsGodotOwnsEffect(&prim, 1, &packets[1]));
}

/* Original look: the kage blob shadow model and unregistered shadow packets become
   subtractive floor quads with the shadow texture; registered effects are not doubled. */
static void CheckOriginalLook(void)
{
    unsigned char data[2048];
    SVECTOR verts[4] = {{-100, 0, -100}, {100, 0, -100}, {-100, 0, 100}, {100, 0, 100}};
    u_char vindices[4] = {0, 1, 2, 3};
    u_char uvs[8] = {0, 0, 255, 0, 0, 255, 255, 255};
    u_short texids[1] = {900};
    DG_MDL model = {0};
    model.n_faces = 1;
    model.n_verts = 4;
    model.verts = verts;
    model.vindices = vindices;
    model.uvs = uvs;
    model.texids = texids;
    static union { DG_OBJS objects; unsigned char bytes[sizeof(DG_OBJS) + sizeof(DG_OBJ)]; } storage;
    memset(&storage, 0, sizeof(storage));
    DG_OBJS *objects = &storage.objects;
    objects->n_models = 1;
    objects->objs[0].model = &model;
    objects->objs[0].world.m[0][0] = objects->objs[0].world.m[1][1] = objects->objs[0].world.m[2][2] = 4096;
    objects->objs[0].world.t[1] = 500;
    shadow_objects = objects;
    POLY_FT4 packets[2] = {{0}};
    packets[0].code = 0x2f;
    packets[1].code = 0x2f;
    SVECTOR points[8] = {{0}};
    DG_PRIM prim = {0};
    prim.type = DG_PRIM_POLY_FT4;
    prim.prim_count = 2;
    prim.pos = points;
    prim.psize = sizeof(POLY_FT4);
    prim.voffset = offsetof(POLY_FT4, x0);
    prim.vstep = 8;
    prim.packs[0] = packets;
    prim.world.m[0][0] = prim.world.m[1][1] = prim.world.m[2][2] = 4096;
    DG_OBJS *queue[] = {objects, (DG_OBJS *)&prim};
    DG_CHANL channel = {0};
    channel.queue = queue;
    channel.objs_index = 1;
    channel.prim_index = 1;
    channel.queue_size = 2;
    channel.eye_inv.m[0][0] = channel.eye_inv.m[1][1] = channel.eye_inv.m[2][2] = 4096;
    /* Off: nothing extra. */
    assert(MgsGodotAppendEffects(&channel, 0, data, sizeof(data)) == 4);
    original_look = 1;
    /* One model face + two packets. */
    assert(MgsGodotAppendEffects(&channel, 0, data, sizeof(data)) == 4 + 3 * 196);
    assert(data[0] == 3);
    uint32_t identity;
    memcpy(&identity, data + 4, 4);
    assert(identity == 900);
    /* Packet corners take model corners 0, 1, 3, 2 (opack.c): (-100,-100), (100,-100), (100,100), (-100,100). */
    assert(ReadFloat(data, 8) == -0.1f && ReadFloat(data, 8 + 4) == -0.5f && ReadFloat(data, 8 + 8) == 0.1f);
    assert(ReadFloat(data, 8 + 48 * 2) == 0.1f && ReadFloat(data, 8 + 48 * 2 + 8) == -0.1f);
    assert(ReadFloat(data, 8 + 48 * 3) == -0.1f && ReadFloat(data, 8 + 48 * 3 + 8) == -0.1f);
    /* Subtractive mode 2 (blend 3) plus the footprint flag, floor bias, grey shade. */
    assert(ReadFloat(data, 8 + 12) == 0.002f);
    assert(ReadFloat(data, 8 + 36) == 3 + 128);
    assert(ReadFloat(data, 8 + 24) == 72.0f / 128.0f);
    /* Packet corner 2 (model corner 3) samples the texture's far corner. */
    assert(fabsf(ReadFloat(data, 8 + 48 * 2 + 16) - 63.5f / 64.0f) < 0.0001f);
    assert(fabsf(ReadFloat(data, 8 + 48 * 2 + 20) - 31.5f / 32.0f) < 0.0001f);
    /* A registered packet is drawn once, as its registered effect. */
    MgsGodotRegisterEffect(&prim, 42, 0, 1);
    packets[0].code = 0x2e;
    assert(MgsGodotAppendEffects(&channel, 0, data, sizeof(data)) == 4 + 3 * 196);
    MgsGodotRemoveEffect(&prim);
    objects->flag |= DG_FLAG_INVISIBLE;
    assert(MgsGodotAppendEffects(&channel, 0, data, sizeof(data)) == 4 + 1 * 196);
    original_look = 0;
    shadow_objects = NULL;
}

/* VR: unregistered world sprites (a guard's "!") are sent too, their texture found from the
   packet; tiles (chaff) go as screen-sized squares; quads hanging from Snake's body are not. */
static void CheckVrSprites(void)
{
    unsigned char data[4 + 4 * 196];
    POLY_FT4 packets[2] = {{0}};
    TILE tiles[1] = {{0}};
    SVECTOR points[2] = {{0, 800, 0}, {0, 800, 0}};
    SVECTOR tile_points[1] = {{100, 0, 0}};
    RECT rectangle = {40, 40, 80, 80};
    MATRIX body;
    DG_PRIM prim = {0}, chaff = {0};
    memset(TexSets, 0, sizeof(TexSets));
    TexSets[7] = (DG_TEX){.id = 43, .tpage = 0x1d | (1 << 5), .clut = 0x7a40, .off_x = 64, .off_y = 32, .w = 31, .h = 31};
    prim.type = DG_PRIM_POLY_FT4 | DG_PRIM_RECTANGLE;
    prim.prim_count = 2;
    prim.pos = points;
    prim.rect = &rectangle;
    prim.psize = sizeof(POLY_FT4);
    prim.voffset = offsetof(POLY_FT4, x0);
    prim.vstep = 8;
    prim.packs[0] = packets;
    prim.world.m[0][0] = prim.world.m[1][1] = prim.world.m[2][2] = 4096;
    for (int face = 0; face < 2; ++face) {
        packets[face].code = 0x2e;
        packets[face].tpage = 0x1d | (2 << 5); /* another blend rate: same texture */
        packets[face].clut = 0x7a40;
        packets[face].u0 = 64 + 16;
        packets[face].v0 = 32;
    }
    packets[1].clut = 0x1234; /* no loaded texture: left out */
    chaff.type = DG_PRIM_TILE | DG_PRIM_RECTANGLE;
    chaff.prim_count = 1;
    chaff.pos = tile_points;
    chaff.psize = sizeof(TILE);
    chaff.packs[0] = tiles;
    chaff.world = prim.world;
    tiles[0].code = 0x60;
    tiles[0].w = tiles[0].h = 2;
    DG_OBJS *queue[] = {(DG_OBJS *)&prim, (DG_OBJS *)&chaff};
    DG_CHANL channel = {0};
    channel.queue = queue;
    channel.queue_size = 2;
    channel.eye_inv = prim.world;
    assert(MgsGodotAppendEffects(&channel, 0, data, sizeof(data)) == 4);
    vr_enabled = 1;
    assert(MgsGodotAppendEffects(&channel, 0, data, sizeof(data)) == 4 + 2 * 196);
    assert(data[0] == 2);
    uint32_t identity;
    memcpy(&identity, data + 4, 4);
    assert(identity == 43);
    assert(((unsigned)ReadFloat(data, 44) & 1024) != 0);
    assert(fabsf(ReadFloat(data, 8 + 16) - 16.5f / 32.0f) < 0.0001f);
    memcpy(&identity, data + 4 + 196, 4);
    assert(identity == MGS_GODOT_EFFECT_SNOW);
    /* Hanging from Snake's hidden body: left out. */
    prim.root = &body;
    chaff.root = &body;
    vr_hidden_root = &body;
    assert(MgsGodotAppendEffects(&channel, 0, data, sizeof(data)) == 4);
    vr_hidden_root = NULL;
    vr_enabled = 0;
    memset(TexSets, 0, sizeof(TexSets));
}

/* VR: the elevator's floor numbers (evpanel.c) lie in the plane of the wall. Raised one-sided
   quads step towards the eye; every other sprite stays where the game put it. */
static void CheckVrPanel(void)
{
    unsigned char data[4 + 2 * 196];
    POLY_FT4 packets[2] = {{0}};
    SVECTOR points[8] = {{-69, 64, 0}, {69, 64, 0}, {-69, -64, 0}, {69, -64, 0},
                         {-69, -64, 0}, {69, -64, 0}, {-69, -192, 0}, {69, -192, 0}};
    DG_PRIM prim = {0};
    memset(TexSets, 0, sizeof(TexSets));
    TexSets[7] = (DG_TEX){.id = 43, .tpage = 0x1d, .clut = 0x7a40, .off_x = 64, .off_y = 32, .w = 31, .h = 31};
    prim.type = DG_PRIM_ONESIDE | DG_PRIM_POLY_FT4;
    prim.prim_count = 2;
    prim.raise = 1000;
    prim.pos = points;
    prim.psize = sizeof(POLY_FT4);
    prim.voffset = offsetof(POLY_FT4, x0);
    prim.vstep = 8;
    prim.packs[0] = packets;
    prim.world.m[0][0] = prim.world.m[1][1] = prim.world.m[2][2] = 4096;
    for (int face = 0; face < 2; ++face) {
        packets[face].code = 0x2e;
        packets[face].tpage = 0x1d;
        packets[face].clut = 0x7a40;
        packets[face].u0 = 64;
        packets[face].v0 = 32;
    }
    DG_OBJS *queue[] = {(DG_OBJS *)&prim};
    DG_CHANL channel = {0};
    channel.queue = queue;
    channel.queue_size = 1;
    channel.eye_inv = prim.world;
    /* Flat window: the game's own packets draw the numbers, nothing is sent. */
    assert(MgsGodotAppendEffects(&channel, 0, data, sizeof(data)) == 4);
    vr_enabled = 1;
    assert(MgsGodotAppendEffects(&channel, 0, data, sizeof(data)) == sizeof(data));
    for (int corner = 0; corner < 8; ++corner) {
        const unsigned start = 8 + corner / 4 * 196 + corner % 4 * 48;
        assert(ReadFloat(data, start) == points[corner].vx / 1000.0f);
        assert(ReadFloat(data, start + 12) == 0.002f);
    }
    prim.raise = 0;
    assert(MgsGodotAppendEffects(&channel, 0, data, sizeof(data)) == sizeof(data));
    assert(ReadFloat(data, 8 + 12) == 0);
    prim.raise = 1000;
    prim.type &= ~DG_PRIM_ONESIDE;
    assert(MgsGodotAppendEffects(&channel, 0, data, sizeof(data)) == sizeof(data));
    assert(ReadFloat(data, 8 + 12) == 0);
    vr_enabled = 0;
    memset(TexSets, 0, sizeof(TexSets));
}

/* VR: a beam model built by code (the REX lasers) has no Godot asset; each face libdg shaded
   this frame becomes a world quad with its packet's colours, UVs and blend. */
static void CheckVrBeamModels(void)
{
    unsigned char data[4 + 4 * 196];
    SVECTOR verts[4] = {{-100, 0, 1000}, {100, 0, 1000}, {-100, 0, 3000}, {100, 0, 3000}};
    u_char vindices[8] = {0, 1, 2, 3, 0, 1, 2, 3};
    DG_MDL model = {0};
    model.n_faces = 2;
    model.n_verts = 4;
    model.verts = verts;
    model.vindices = vindices;
    static union { DG_OBJS objects; unsigned char bytes[sizeof(DG_OBJS) + sizeof(DG_OBJ)]; } storage;
    memset(&storage, 0, sizeof(storage));
    DG_OBJS *objects = &storage.objects;
    objects->n_models = 1;
    objects->objs[0].model = &model;
    objects->objs[0].bound_mode = 1;
    objects->objs[0].world.m[0][0] = objects->objs[0].world.m[1][1] = objects->objs[0].world.m[2][2] = 4096;
    POLY_GT4 packets[2] = {{0}};
    objects->objs[0].packs[0] = packets;
    memset(TexSets, 0, sizeof(TexSets));
    TexSets[3] = (DG_TEX){.id = 43, .tpage = 0x1d, .clut = 0x7a40, .off_x = 64, .off_y = 32, .w = 31, .h = 31};
    packets[0].tag = 0x1234;
    packets[0].code = 0x3e;
    packets[0].tpage = 0x1d | (1 << 5);
    packets[0].clut = 0x7a40;
    packets[0].u0 = packets[0].u2 = 64;
    packets[0].u1 = packets[0].u3 = 64 + 31;
    packets[0].v0 = packets[0].v1 = 32;
    packets[0].v2 = packets[0].v3 = 32 + 31;
    packets[0].r0 = 128;
    packets[0].g2 = 64;
    packets[1] = packets[0];
    packets[1].tag = 0; /* culled this frame: not drawn natively either */
    DG_OBJS *queue[] = {objects};
    DG_CHANL channel = {0};
    channel.queue = queue;
    channel.objs_index = 1;
    channel.eye_inv = objects->objs[0].world;
    vr_enabled = 1;
    /* Not a generated beam: nothing. */
    assert(MgsGodotAppendEffects(&channel, 0, data, sizeof(data)) == 4);
    beam_objects = objects;
    assert(MgsGodotAppendEffects(&channel, 0, data, sizeof(data)) == 4 + 196);
    uint32_t identity;
    memcpy(&identity, data + 4, 4);
    assert(data[0] == 1 && identity == 43);
    /* Packet corners take model corners 0, 1, 3, 2: (-100,1000), (100,1000), (100,3000), (-100,3000). */
    assert(ReadFloat(data, 8) == -0.1f && ReadFloat(data, 8 + 8) == -1.0f);
    assert(ReadFloat(data, 8 + 48 * 2) == 0.1f && ReadFloat(data, 8 + 48 * 2 + 8) == -3.0f);
    assert(ReadFloat(data, 8 + 48 * 3) == -0.1f && ReadFloat(data, 8 + 48 * 3 + 8) == -3.0f);
    assert(ReadFloat(data, 8 + 16) == 0.5f / 32 && ReadFloat(data, 8 + 24) == 1.0f);
    /* Packet corner 2 keeps its own packet UV and colour (u2, v2, g2). */
    assert(ReadFloat(data, 8 + 48 * 2 + 16) == 0.5f / 32 && ReadFloat(data, 8 + 48 * 2 + 20) == 31.5f / 32);
    assert(ReadFloat(data, 8 + 48 * 2 + 28) == 0.5f);
    /* Semi-transparent mode 1 (additive, blend 2) as a VR effect. */
    assert(ReadFloat(data, 8 + 36) == (2 | 1024));
    objects->flag |= DG_FLAG_INVISIBLE;
    assert(MgsGodotAppendEffects(&channel, 0, data, sizeof(data)) == 4);
    objects->flag &= ~DG_FLAG_INVISIBLE;
    vr_enabled = 0;
    assert(MgsGodotAppendEffects(&channel, 0, data, sizeof(data)) == 4);
    beam_objects = NULL;
    memset(TexSets, 0, sizeof(TexSets));
}

int main(void)
{
    CheckOriginalLook();
    CheckVrSprites();
    CheckVrPanel();
    CheckVrBeamModels();
    unsigned char data[1024];
    POLY_FT4 packets[2] = {{0}};
    SVECTOR points[8] = {{1000, 2000, -3000}};
    RECT rectangle = {100, 200, 300, 400};
    DG_PRIM prim = {0};
    prim.type = DG_PRIM_POLY_FT4 | DG_PRIM_RECTANGLE;
    prim.prim_count = 2;
    prim.group_id = 1;
    prim.pos = points;
    prim.rect = &rectangle;
    prim.psize = sizeof(POLY_FT4);
    prim.voffset = offsetof(POLY_FT4, x0);
    prim.vstep = 8;
    prim.packs[0] = packets;
    prim.world.m[0][0] = prim.world.m[1][1] = prim.world.m[2][2] = 4096;
    DG_OBJS *queue[] = {(DG_OBJS *)&prim};
    DG_CHANL channel = {0};
    channel.eye_inv = prim.world;
    channel.queue = queue;
    channel.queue_size = 1;
    channel.screen = 320;
    packets[0].code = packets[1].code = 0x2e;
    packets[0].r0 = 64;
    packets[0].u0 = 32;
    MgsGodotRegisterEffect(&prim, 42, 0, 1);
    assert(MgsGodotAppendEffects(&channel, 0, data, sizeof(data)) == 200);
    assert(data[0] == 1 && data[4] == 42);
    /* Zero tag, behind-camera centre and bogus projected pixels cannot remove or distort it. */
    for (int corner = 0; corner < 4; ++corner) {
        const unsigned start = 8 + corner * 48;
        assert(ReadFloat(data, start) == 1 && ReadFloat(data, start + 4) == -2);
        assert(ReadFloat(data, start + 8) == 3);
        assert(fabsf(ReadFloat(data, start + 40) - (corner & 1 ? 0.2f : -0.1f)) < 0.00001f);
        assert(fabsf(ReadFloat(data, start + 44) - (corner & 2 ? -0.2f : 0.2f) * 64 / 58) < 0.00001f);
    }
    assert(ReadFloat(data, 32) == 0.5f);
    packets[0].x0 = 32767;
    assert(MgsGodotAppendEffects(&channel, 0, data, sizeof(data)) == 200);
    assert(ReadFloat(data, 8) == 1);
    prim.type |= DG_PRIM_INVISIBLE;
    assert(MgsGodotAppendEffects(&channel, 0, data, sizeof(data)) == 4);
    CheckSnow();
    CheckRipple();
    CheckBeam();
    prim.type &= ~DG_PRIM_INVISIBLE;
    prim.group_id = 2;
    assert(MgsGodotAppendEffects(&channel, 0, data, sizeof(data)) == 4);
    prim.group_id = 1;
    prim.type &= ~DG_PRIM_RECTANGLE;
    assert(MgsGodotAppendEffects(&channel, 0, data, sizeof(data)) == 200);
    assert(ReadFloat(data, 48) == 0 && ReadFloat(data, 52) == 0);
    MgsGodotRemoveEffect(&prim);
    MgsGodotRegisterEffect(&prim, 42, 1, 1);
    assert(MgsGodotAppendEffects(&channel, 0, data, sizeof(data)) == 200);
    MgsGodotRemoveEffect(&prim);
    assert(MgsGodotAppendEffects(&channel, 0, data, sizeof(data)) == 4);
    CheckLamp(&channel, &prim);
    puts("World effects survive native culling and preserve billboard dimensions.");
    return 0;
}
