#include "mgs_native.h"
#include "mgs_godot_scene.h"
#include "mgs_first_person.h"
#include "mgs_vr.h"
#include "libdg/libdg.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#undef fprintf

enum { EFFECT_LIMIT = 1024, EFFECT_EMISSIVE = 8, EFFECT_ONE_SIDED = 16,
       EFFECT_BEAM = 32, EFFECT_RIPPLE = 64, EFFECT_FOOTPRINT = 128,
       EFFECT_SUBTRACT = 256, EFFECT_GROUND = 512,
       /* VR-only sprite found from its packet: a texture Godot lacks is skipped, not fatal. */
       EFFECT_VR = 1024 };
typedef struct { DG_PRIM *prim; unsigned texture, flags; int first_face, face_count; } Effect;
typedef struct { float position[4], uv_color[4], color_blend[4]; } EffectVertex;
static Effect effects[EFFECT_LIMIT];

static void EffectFailure(const char *message) {
    fprintf(stderr, "Godot effects: %s\n", message);
    exit(EXIT_FAILURE);
}

static void RegisterEffect(DG_PRIM *prim, unsigned texture, int first_face, int face_count, unsigned flags) {
    if (first_face < 0 || face_count < 1 || first_face > prim->prim_count - face_count)
        EffectFailure("invalid registered face range");
    for (unsigned i = 0; i < EFFECT_LIMIT; ++i) {
        if (!effects[i].prim || (effects[i].prim == prim && effects[i].first_face == first_face)) {
            effects[i] = (Effect){prim, texture, flags, first_face, face_count};
            return;
        }
    }
    EffectFailure("registry capacity exceeded");
}

void MgsGodotRegisterEffect(DG_PRIM *prim, unsigned texture, int first_face, int face_count) {
    RegisterEffect(prim, texture, first_face, face_count, 0);
}

void MgsGodotRegisterRipple(DG_PRIM *prim, unsigned texture) {
    if (prim->prim_count != 8 || (prim->type & 31) != DG_PRIM_POLY_FT4)
        EffectFailure("surface ripple requires eight native ring quads");
    RegisterEffect(prim, texture, 0, prim->prim_count, EFFECT_RIPPLE);
}

void MgsGodotRegisterFootprint(DG_PRIM *prim, unsigned texture) {
    if (prim->prim_count != 1 || (prim->type & 31) != DG_PRIM_POLY_FT4)
        EffectFailure("footprint requires one native floor quad");
    RegisterEffect(prim, texture, 0, 1, EFFECT_FOOTPRINT);
}

/* Floor decals of any size keep subtractive blending and the footprint surface bias. */
void MgsGodotRegisterGroundDecal(DG_PRIM *prim, unsigned texture) {
    if ((prim->type & 31) != DG_PRIM_POLY_FT4 || (prim->type & DG_PRIM_RECTANGLE))
        EffectFailure("ground decal requires native floor quads");
    RegisterEffect(prim, texture, 0, prim->prim_count, EFFECT_FOOTPRINT);
}

/* Effects whose packets may use the subtractive mode, such as blood pools. */
void MgsGodotRegisterSubtractiveEffect(DG_PRIM *prim, unsigned texture, int first_face, int face_count) {
    RegisterEffect(prim, texture, first_face, face_count, EFFECT_SUBTRACT);
}

/* Emissive light pools laid on the floor, such as the heliport searchlight circles. */
void MgsGodotRegisterGroundLight(DG_PRIM *prim, unsigned texture) {
    if ((prim->type & 31) != DG_PRIM_POLY_FT4 || (prim->type & DG_PRIM_RECTANGLE))
        EffectFailure("ground light requires native floor quads");
    RegisterEffect(prim, texture, 0, prim->prim_count, EFFECT_EMISSIVE | EFFECT_GROUND);
}

void MgsGodotRegisterLamp(DG_PRIM *prim, unsigned texture) {
    RegisterEffect(prim, texture, 0, prim->prim_count,
                   EFFECT_EMISSIVE | ((prim->type & DG_PRIM_ONESIDE) ? EFFECT_ONE_SIDED : 0));
}

void MgsGodotRegisterBeam(DG_PRIM *prim, unsigned texture) {
    RegisterEffect(prim, texture, 0, prim->prim_count, EFFECT_EMISSIVE | EFFECT_BEAM);
}

void MgsGodotRemoveEffect(DG_PRIM *prim) {
    for (unsigned i = 0; i < EFFECT_LIMIT; ++i)
        if (effects[i].prim == prim) effects[i].prim = NULL;
}

static const Effect *FindEffect(const DG_PRIM *prim, int face) {
    for (unsigned i = 0; i < EFFECT_LIMIT; ++i)
        if (effects[i].prim == prim && face >= effects[i].first_face &&
            face - effects[i].first_face < effects[i].face_count) return &effects[i];
    return NULL;
}

unsigned MgsGodotEffectTexture(const DG_PRIM *prim, int face) {
    const Effect *effect = FindEffect(prim, face);
    return effect ? effect->texture : 0;
}

static unsigned PacketPage(const DG_PRIM *prim, const void *packet) {
    const int kind = prim->type & 31;
    return kind == DG_PRIM_POLY_GT4 || kind == DG_PRIM_LINE_GT2 ?
        ((const POLY_GT4 *)packet)->tpage : ((const POLY_FT4 *)packet)->tpage;
}

int MgsGodotOwnsEffect(DG_PRIM *prim, int face, const void *packet) {
    const int kind = prim->type & 31;
    if (prim->type & (DG_PRIM_ON_CAMERA | DG_PRIM_SORTONLY | DG_PRIM_FREEPACKS)) return 0;
    const Effect *effect = FindEffect(prim, face);
    if (!effect || !prim->pos) return 0;
    const unsigned identity = effect->texture;
    if (identity == MGS_GODOT_EFFECT_SNOW)
        return kind == DG_PRIM_TILE && (prim->type & DG_PRIM_RECTANGLE) && prim->pos;
    const int beam = (effect->flags & EFFECT_BEAM) &&
        (kind == DG_PRIM_LINE_FT2 || kind == DG_PRIM_LINE_GT2) && !(prim->type & DG_PRIM_RECTANGLE);
    if (!beam && kind != DG_PRIM_POLY_FT4 && kind != DG_PRIM_POLY_GT4) return 0;
    if (!identity) return 0;
    const unsigned page = PacketPage(prim, packet);
    const unsigned code = ((const POLY_FT4 *)packet)->code;
    /* Only effects registered as floor decals or subtractive transfer subtractive blending. */
    return (page & 0x180) != 0x100 &&
        (!(code & 2) || ((page >> 5) & 3) != 2 || (effect->flags & (EFFECT_FOOTPRINT | EFFECT_SUBTRACT)));
}

static void TransformPoint(float out[3], const MATRIX *matrix, const float in[3]) {
    for (int row = 0; row < 3; ++row) {
        out[row] = (float)matrix->t[row];
        for (int column = 0; column < 3; ++column)
            out[row] += matrix->m[row][column] * in[column] / 4096.0f;
    }
}

static void EffectPosition(float out[4], const DG_CHANL *channel, const DG_PRIM *prim,
                           int face, int corner) {
    const int kind = prim->type & 31;
    const int line = kind == DG_PRIM_LINE_FT2 || kind == DG_PRIM_LINE_GT2;
    const int index = line ? face * 2 + (corner & 1) : face * 4 + corner;
    const SVECTOR *source = &prim->pos[(prim->type & DG_PRIM_RECTANGLE) ? face : index];
    const float local[] = {source->vx, source->vy, source->vz};
    float world[3], view[3];
    TransformPoint(world, &prim->world, local);
    TransformPoint(view, &channel->eye_inv, world);
    out[0] = view[0] / 1000.0f;
    out[1] = -view[1] / 1000.0f;
    out[2] = -view[2] / 1000.0f;
    out[3] = 0;
}

static void EffectQuad(EffectVertex out[4], const DG_CHANL *channel, const DG_PRIM *prim,
                       int face, const unsigned char *packet, const DG_TEX *texture, unsigned flags) {
    const unsigned code = ((const POLY_FT4 *)packet)->code;
    const unsigned blend = ((code & 2) ? 1 + ((PacketPage(prim, packet) >> 5) & 3) : 0) | flags;
    const int raw = (flags & EFFECT_EMISSIVE) && (code & 1);
    const int kind = prim->type & 31;
    const int gouraud = kind == DG_PRIM_POLY_GT4 || kind == DG_PRIM_LINE_GT2;
    /* Blood pools and splats (subtractive) lie on floors and walls like footprints. */
    const float surface_bias = (flags & (EFFECT_FOOTPRINT | EFFECT_GROUND | EFFECT_SUBTRACT)) ? 0.002f :
        texture->id == GV_StrCode("ripple") ? 0.001f : 0.0f;
    for (int corner = 0; corner < 4; ++corner) {
        const unsigned char *uv = packet + prim->voffset + corner * prim->vstep + 4;
        const unsigned char *color = packet + prim->voffset - 4 + (gouraud ? corner * prim->vstep : 0);
        EffectPosition(out[corner].position, channel, prim, face, corner);
        out[corner].position[3] = surface_bias;
        out[corner].uv_color[0] = ((unsigned char)(uv[0] - texture->off_x) + 0.5f) / (texture->w + 1);
        out[corner].uv_color[1] = ((unsigned char)(uv[1] - texture->off_y) + 0.5f) / (texture->h + 1);
        out[corner].uv_color[2] = raw ? 1.0f : color[0] / 128.0f;
        out[corner].uv_color[3] = raw ? 1.0f : color[1] / 128.0f;
        out[corner].color_blend[0] = raw ? 1.0f : color[2] / 128.0f;
        out[corner].color_blend[1] = (float)blend;
        out[corner].color_blend[2] = out[corner].color_blend[3] = 0;
        if (prim->type & DG_PRIM_RECTANGLE) {
            const RECT *rect = prim->rect;
            if (!rect) EffectFailure("billboard has no rectangle");
            out[corner].color_blend[2] = ((corner & 1 ? rect->w : 0) - rect->x) / 1000.0f;
            out[corner].color_blend[3] = (rect->y - (corner & 2 ? rect->h : 0)) * (64.0f / 58000.0f);
        }
    }
}

static void SnowQuad(EffectVertex out[4], const DG_CHANL *channel, const DG_PRIM *prim,
                     int face, const TILE *packet) {
    for (int corner = 0; corner < 4; ++corner) {
        EffectPosition(out[corner].position, channel, prim, face, corner);
        out[corner].uv_color[0] = corner & 1 ? 1.0f : 0.0f;
        out[corner].uv_color[1] = corner & 2 ? 1.0f : 0.0f;
        out[corner].uv_color[2] = packet->r0 / 255.0f;
        out[corner].uv_color[3] = packet->g0 / 255.0f;
        out[corner].color_blend[0] = packet->b0 / 255.0f;
        out[corner].color_blend[2] = corner & 1 ? packet->w : 0;
        out[corner].color_blend[3] = corner & 2 ? -packet->h : 0;
    }
}

/* ---- Original look (MgsGodotOriginalLook): what the 3D path otherwise drops. */

static void PushQuad(unsigned char *destination, uint32_t capacity, uint32_t *bytes,
                     unsigned texture, const EffectVertex vertices[4]) {
    struct { uint32_t texture; EffectVertex vertices[4]; } quad = {0};
    if (sizeof(quad) > capacity - *bytes) EffectFailure("scene capacity exceeded");
    quad.texture = texture;
    memcpy(quad.vertices, vertices, sizeof(quad.vertices));
    memcpy(destination + *bytes, &quad, sizeof(quad));
    *bytes += sizeof(quad);
}

/* Blob shadow models (Snake's "kage"): every face becomes a floor quad with the shadow
   texture, the model's own UVs and the native semi-transparent mode. The native shade of
   the shadow is a flat grey; 72 is the colour shadow.c configures. */
static uint32_t AppendShadowModels(DG_CHANL *channel, unsigned char *destination,
                                   uint32_t capacity, uint32_t *bytes) {
    const DG_TEX *texture = DG_GetTexture(GV_StrCode("shadow"));
    if (!texture || !texture->id) return 0;
    const unsigned blend = 1 + ((texture->tpage >> 5) & 3) + EFFECT_FOOTPRINT;
    const float shade = 72.0f / 128.0f;
    /* Model corner order -> packet corner order (opack.c: u2 takes uv[6], u3 uv[4]). */
    static const int corner_of[4] = {0, 1, 3, 2};
    uint32_t count = 0;
    for (int index = 0; index < channel->objs_index; ++index) {
        DG_OBJS *objects = channel->queue[index];
        if (!MgsGodotRetainObjects(objects)) continue;
        for (int part = 0; part < objects->n_models; ++part) {
            if (!MgsGodotShadowModelPart(objects, part)) continue;
            const DG_OBJ *object = &objects->objs[part];
            const DG_MDL *model = object->model;
            if (!model || !model->verts || !model->vindices || !model->uvs) continue;
            for (int face = 0; face < model->n_faces; ++face) {
                EffectVertex vertices[4] = {0};
                for (int corner = 0; corner < 4; ++corner) {
                    const int source = corner_of[corner];
                    const int vertex = model->vindices[face * 4 + source];
                    if (vertex >= model->n_verts) EffectFailure("shadow model vertex out of range");
                    const SVECTOR *point = &model->verts[vertex];
                    const float local[] = {point->vx, point->vy, point->vz};
                    float world[3], view[3];
                    TransformPoint(world, &object->world, local);
                    TransformPoint(view, &channel->eye_inv, world);
                    vertices[corner].position[0] = view[0] / 1000.0f;
                    vertices[corner].position[1] = -view[1] / 1000.0f;
                    vertices[corner].position[2] = -view[2] / 1000.0f;
                    vertices[corner].position[3] = 0.002f;
                    const unsigned char *uv = model->uvs + face * 8 + source * 2;
                    vertices[corner].uv_color[0] = (uv[0] * (texture->w + 1) / 256 + 0.5f) / (texture->w + 1);
                    vertices[corner].uv_color[1] = (uv[1] * (texture->h + 1) / 256 + 0.5f) / (texture->h + 1);
                    vertices[corner].uv_color[2] = vertices[corner].uv_color[3] = shade;
                    vertices[corner].color_blend[0] = shade;
                    vertices[corner].color_blend[1] = (float)blend;
                }
                PushQuad(destination, capacity, bytes, texture->id, vertices);
                ++count;
            }
        }
    }
    return count;
}

/* Packets the 3D path drops: floor shadows under items and actors (POLY_FT4 with the
   shadow texture) and emitter halos (MGS_GODOT_LEGACY_GLOW prims, texture sfex0236). */
static uint32_t AppendLegacyPackets(DG_CHANL *channel, int buffer_index, unsigned char *destination,
                                    uint32_t capacity, uint32_t *bytes) {
    const DG_TEX *shadow = DG_GetTexture(GV_StrCode("shadow"));
    const DG_TEX *halo = DG_GetTexture(GV_StrCode("sfex0236"));
    uint32_t count = 0;
    for (int index = channel->prim_index; index < channel->queue_size; ++index) {
        DG_PRIM *prim = (DG_PRIM *)channel->queue[index];
        if ((prim->type & DG_PRIM_INVISIBLE) ||
            (prim->group_id && !(prim->group_id & DG_CurrentGroupID))) continue;
        if (!prim->pos || (prim->type & (DG_PRIM_ON_CAMERA | DG_PRIM_SORTONLY | DG_PRIM_FREEPACKS))) continue;
        const int kind = prim->type & 31;
        const int glow = (prim->type & MGS_GODOT_LEGACY_GLOW) != 0;
        if (kind != DG_PRIM_POLY_FT4 && kind != DG_PRIM_POLY_GT4) continue;
        if ((prim->type & DG_PRIM_RECTANGLE) && !prim->rect) continue;
        for (int face = 0; face < prim->prim_count; ++face) {
            const unsigned char *packet = (unsigned char *)prim->packs[buffer_index] + face * prim->psize;
            if (FindEffect(prim, face)) continue;
            const DG_TEX *texture = NULL;
            unsigned flags = 0;
            if (glow) {
                texture = halo;
                flags = EFFECT_EMISSIVE;
            } else if (MgsGodotLegacyShadowPacket(packet, prim->type)) {
                texture = shadow;
                flags = EFFECT_FOOTPRINT;
            }
            if (!texture || !texture->id) continue;
            EffectVertex vertices[4];
            EffectQuad(vertices, channel, prim, face, packet, texture, flags);
            PushQuad(destination, capacity, bytes, texture->id, vertices);
            ++count;
        }
    }
    return count;
}

static uint32_t AppendOriginalLook(DG_CHANL *channel, int buffer_index, unsigned char *destination,
                                   uint32_t capacity, uint32_t *bytes) {
    return AppendShadowModels(channel, destination, capacity, bytes) +
        AppendLegacyPackets(channel, buffer_index, destination, capacity, bytes);
}

/* ---- VR: the game's own sprites in the headset.

   The flat window composes every packet the Godot scene does not own on top of the world, so
   a sprite nobody registered (the guards' "!" and "?", the dogs' hearts, sparks, chaff, ...) is
   still seen there. The headset only draws the shared 3D world: during VR gameplay every such
   textured world-space quad and every world-space tile is sent as a world effect too. The
   texture is found from the packet itself (page, palette and UVs inside a loaded texture).
   Quads hanging from Snake's hidden body are left out: the VR hands show their own models. */

static const DG_TEX *PacketTexture(const unsigned char *packet, int kind) {
    static unsigned cached_page = ~0u, cached_clut = ~0u, cached_u = ~0u, cached_v = ~0u;
    static const DG_TEX *cached;
    const unsigned page = kind == DG_PRIM_POLY_GT4 ? ((const POLY_GT4 *)packet)->tpage : ((const POLY_FT4 *)packet)->tpage;
    const unsigned clut = kind == DG_PRIM_POLY_GT4 ? ((const POLY_GT4 *)packet)->clut : ((const POLY_FT4 *)packet)->clut;
    const unsigned u = kind == DG_PRIM_POLY_GT4 ? ((const POLY_GT4 *)packet)->u0 : ((const POLY_FT4 *)packet)->u0;
    const unsigned v = kind == DG_PRIM_POLY_GT4 ? ((const POLY_GT4 *)packet)->v0 : ((const POLY_FT4 *)packet)->v0;
    /* The texture table is reloaded between stages: a cached entry must still match. */
    if (page == cached_page && clut == cached_clut && u == cached_u && v == cached_v &&
        (cached && (cached->id &&(cached->tpage & ~0x60u) == (page & ~0x60u) && cached->clut == clut)))
        return cached;
    extern DG_TEX TexSets[DG_MAX_TEXTURES];
    const DG_TEX *found = NULL;
    for (int index = 0; index < DG_MAX_TEXTURES; ++index) {
        const DG_TEX *texture = &TexSets[index];
        if (!texture->id || texture->id == 0xffff) continue;
        if ((texture->tpage & ~0x60u) != (page & ~0x60u) || texture->clut != clut) continue;
        if (u < texture->off_x || u > (unsigned)texture->off_x + texture->w ||
            v < texture->off_y || v > (unsigned)texture->off_y + texture->h) continue;
        found = texture;
        break;
    }
    cached_page = page;
    cached_clut = clut;
    cached_u = u;
    cached_v = v;
    cached = found;
    return found;
}

/* A one-sided quad the game raises in its sort order lies on a wall: the elevator's floor
   numbers and call lamp (evpanel.c) are in the very plane of the wall behind them. The PS1 and
   the flat window draw them over it; with a depth buffer the two flickered in the headset, so
   they get the same small step towards the eye as the floor decals. */
static int VrOnWall(const DG_PRIM *prim) {
    return prim->raise > 0 && (prim->type & DG_PRIM_ONESIDE) && !(prim->type & DG_PRIM_RECTANGLE);
}

/* The same for the registered texture lamps (lamp.c): the elevator's floor display, the signs
   beside the doors. Some have no raise at all and still lie in their wall. */
static int VrLampOnWall(const DG_PRIM *prim, unsigned flags) {
    return (flags & EFFECT_ONE_SIDED) && prim->raise >= 0 && !(prim->type & DG_PRIM_RECTANGLE);
}

static void StepTowardsEye(EffectVertex vertices[4]) {
    for (int corner = 0; corner < 4; ++corner) vertices[corner].position[3] = 0.002f;
}

static uint32_t AppendVrSprites(DG_CHANL *channel, int buffer_index, unsigned char *destination,
                                uint32_t capacity, uint32_t *bytes) {
    unsigned flags = 0;
    int eye[3], facing[2];
    MgsVrGetView(&flags, eye, facing);
    if (!(flags & MGS_VR_VIEW_GAMEPLAY) || (flags & MGS_VR_VIEW_PHOTO)) return 0;
    uint32_t count = 0;
    for (int index = channel->prim_index; index < channel->queue_size; ++index) {
        DG_PRIM *prim = (DG_PRIM *)channel->queue[index];
        if ((prim->type & (DG_PRIM_INVISIBLE | MGS_GODOT_LEGACY_GLOW)) ||
            (prim->group_id && !(prim->group_id & DG_CurrentGroupID))) continue;
        if (!prim->pos || (prim->type & (DG_PRIM_ON_CAMERA | DG_PRIM_SORTONLY | DG_PRIM_FREEPACKS))) continue;
        if (MgsFirstPersonHidesMatrix(prim->root)) continue;
        const int kind = prim->type & 31;
        const int tile = kind == DG_PRIM_TILE && (prim->type & DG_PRIM_RECTANGLE);
        if (!tile && kind != DG_PRIM_POLY_FT4 && kind != DG_PRIM_POLY_GT4) continue;
        if ((prim->type & DG_PRIM_RECTANGLE) && !prim->rect && !tile) continue;
        for (int face = 0; face < prim->prim_count; ++face) {
            const unsigned char *packet = (unsigned char *)prim->packs[buffer_index] + face * prim->psize;
            if (FindEffect(prim, face)) continue;
            EffectVertex vertices[4];
            if (tile) {
                SnowQuad(vertices, channel, prim, face, (const TILE *)packet);
                vertices[0].color_blend[1] = vertices[1].color_blend[1] =
                    vertices[2].color_blend[1] = vertices[3].color_blend[1] = (float)EFFECT_VR;
                PushQuad(destination, capacity, bytes, MGS_GODOT_EFFECT_SNOW, vertices);
                ++count;
                continue;
            }
            const unsigned code = ((const POLY_FT4 *)packet)->code;
            if (!(code & 4) || MgsGodotLegacyShadowPacket(packet, prim->type)) continue;
            const DG_TEX *texture = PacketTexture(packet, kind);
            if (!texture) continue;
            EffectQuad(vertices, channel, prim, face, packet, texture, EFFECT_VR);
            if (VrOnWall(prim)) StepTowardsEye(vertices);
            PushQuad(destination, capacity, bytes, texture->id, vertices);
            ++count;
        }
    }
    return count;
}

/* Beam models built by game code (MGS_GODOT_GENERATED_BEAM: the REX lasers) have no Godot
   asset. Each face libdg shaded this frame becomes a world quad with its own packet: colours,
   UVs and semi-transparent mode. A face left unshaded (tag 0) is not drawn natively either. */
static uint32_t AppendVrBeamModels(DG_CHANL *channel, int buffer_index, unsigned char *destination,
                                   uint32_t capacity, uint32_t *bytes) {
    /* Model corner order -> packet corner order (opack.c: u2 takes uv[6], u3 uv[4]). */
    static const int corner_of[4] = {0, 1, 3, 2};
    unsigned flags = 0;
    int eye[3], facing[2];
    MgsVrGetView(&flags, eye, facing);
    if (!(flags & MGS_VR_VIEW_GAMEPLAY) || (flags & MGS_VR_VIEW_PHOTO)) return 0;
    uint32_t count = 0;
    for (int index = 0; index < channel->objs_index; ++index) {
        DG_OBJS *objects = channel->queue[index];
        if (MgsGodotGeneratedKind(objects) != MGS_GODOT_GENERATED_BEAM || !MgsGodotRetainObjects(objects))
            continue;
        for (int part = 0; part < objects->n_models; ++part) {
            const DG_OBJ *object = &objects->objs[part];
            const DG_MDL *model = object->model;
            const POLY_GT4 *packets = object->packs[buffer_index];
            if (!object->bound_mode || !packets || !model || !model->verts || !model->vindices) continue;
            for (int face = 0; face < model->n_faces; ++face) {
                const POLY_GT4 *packet = &packets[face];
                if (!(packet->tag & 0xffffu) || (packet->code & ~3u) != 0x3c) continue;
                const DG_TEX *texture = PacketTexture((const unsigned char *)packet, DG_PRIM_POLY_GT4);
                if (!texture) continue;
                const unsigned blend = ((packet->code & 2) ? 1 + ((packet->tpage >> 5) & 3) : 0) | EFFECT_VR;
                const unsigned char *corners[4] = {&packet->r0, &packet->r1, &packet->r2, &packet->r3};
                const unsigned char uvs[4][2] = {{packet->u0, packet->v0}, {packet->u1, packet->v1},
                                                 {packet->u2, packet->v2}, {packet->u3, packet->v3}};
                EffectVertex vertices[4] = {0};
                for (int corner = 0; corner < 4; ++corner) {
                    const int vertex = model->vindices[face * 4 + corner_of[corner]];
                    if (vertex >= model->n_verts) EffectFailure("beam model vertex out of range");
                    const SVECTOR *point = &model->verts[vertex];
                    const float local[] = {point->vx, point->vy, point->vz};
                    float world[3], view[3];
                    TransformPoint(world, &object->world, local);
                    TransformPoint(view, &channel->eye_inv, world);
                    vertices[corner].position[0] = view[0] / 1000.0f;
                    vertices[corner].position[1] = -view[1] / 1000.0f;
                    vertices[corner].position[2] = -view[2] / 1000.0f;
                    vertices[corner].uv_color[0] = ((unsigned char)(uvs[corner][0] - texture->off_x) + 0.5f) / (texture->w + 1);
                    vertices[corner].uv_color[1] = ((unsigned char)(uvs[corner][1] - texture->off_y) + 0.5f) / (texture->h + 1);
                    vertices[corner].uv_color[2] = corners[corner][0] / 128.0f;
                    vertices[corner].uv_color[3] = corners[corner][1] / 128.0f;
                    vertices[corner].color_blend[0] = corners[corner][2] / 128.0f;
                    vertices[corner].color_blend[1] = (float)blend;
                }
                PushQuad(destination, capacity, bytes, texture->id, vertices);
                ++count;
            }
        }
    }
    return count;
}

uint32_t MgsGodotAppendEffects(DG_CHANL *channel, int buffer_index,
                              unsigned char *destination, uint32_t capacity) {
    uint32_t bytes = 4, count = 0;
    if (capacity < bytes) EffectFailure("scene capacity exceeded");
    for (int index = channel->prim_index; index < channel->queue_size; ++index) {
        DG_PRIM *prim = (DG_PRIM *)channel->queue[index];
        if ((prim->type & DG_PRIM_INVISIBLE) ||
            (prim->group_id && !(prim->group_id & DG_CurrentGroupID))) continue;
        for (int face = 0; face < prim->prim_count; ++face) {
            const unsigned char *packet = (unsigned char *)prim->packs[buffer_index] + face * prim->psize;
            if (!MgsGodotOwnsEffect(prim, face, packet)) continue;
            const unsigned identity = MgsGodotEffectTexture(prim, face);
            struct { uint32_t texture; EffectVertex vertices[4]; } quad = {0};
            _Static_assert(sizeof(quad) == 196, "Godot effect quad layout");
            if (sizeof(quad) > capacity - bytes) EffectFailure("scene capacity exceeded");
            quad.texture = identity;
            if (identity == MGS_GODOT_EFFECT_SNOW)
                SnowQuad(quad.vertices, channel, prim, face, (const TILE *)packet);
            else {
                const unsigned flags = FindEffect(prim, face)->flags;
                EffectQuad(quad.vertices, channel, prim, face, packet, DG_GetTexture(identity), flags);
                if (MgsVrEnabled() && VrLampOnWall(prim, flags)) StepTowardsEye(quad.vertices);
            }
            memcpy(destination + bytes, &quad, sizeof(quad));
            bytes += sizeof(quad);
            ++count;
        }
    }
    if (MgsGodotOriginalLook()) count += AppendOriginalLook(channel, buffer_index, destination, capacity, &bytes);
    if (MgsVrEnabled()) {
        count += AppendVrSprites(channel, buffer_index, destination, capacity, &bytes);
        count += AppendVrBeamModels(channel, buffer_index, destination, capacity, &bytes);
    }
    memcpy(destination, &count, 4);
    return bytes;
}
