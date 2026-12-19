#include "mgs_native.h"
#include "mgs_godot_scene.h"
#include "mgs_godot_context.h"
#include "mgs_godot_ui.h"
#include "mgs_godot_bars.h"
#include "mgs_godot_subtitles.h"
#include "mgs_godot_radar.h"
#include "mgs_godot_inventory.h"
#include "mgs_godot_inventory_actions.h"
#include "mgs_godot_codec.h"
#include "mgs_godot_codec_actions.h"
#include "mgs_godot_options.h"
#include "mgs_godot_save.h"
#include "mgs_godot_title.h"
#include "mgs_godot_palettes.h"
#include "mgs_godot_actors.h"
#include "mgs_godot_deformation.h"
#include "mgs_stages.h"
#include "mgs_safety.h"
#include "mgs_video.h"
#include "mgs_first_person.h"
#include "mgs_godot_vr.h"
#include "mgs_vr.h"
#include "libdg/libdg.h"
#include "transport.h"
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <time.h>
#undef fprintf

enum { MODEL_LIMIT = 2048, INSTANCE_LIMIT = 512, PART_LIMIT = 256 };
typedef struct {
    DG_DEF *definition;
    uint32_t identity;
    uint32_t disc;
    char stage[8];
    unsigned char owner[PART_LIMIT];
} Model;
typedef struct {
    DG_OBJS *objects;
    uint32_t identity;
    MgsGodotPalette colors, packets, deformation, textures;
    int live_textures;
    uint64_t deformation_version;
    struct { uint32_t kind; float amount; uint32_t tint; } appearance;
    unsigned char hidden_why[PART_LIMIT];
    /* Last colours and blend of each face from a frame that shaded it (see LastShaded). */
    unsigned char *shaded;
    uint32_t shaded_faces;
} Instance;

static Instance *FindInstance(const DG_OBJS *objects);
static Model *FindModel(const DG_DEF *definition);

static Model models[MODEL_LIMIT];
static Instance instances[INSTANCE_LIMIT];
static uint32_t next_instance;
static unsigned char scene_data[64 * 1024 * 1024];

int MgsGodotSceneEnabled(void) {
    static int enabled = -1;
    if (enabled < 0) {
        const char *setting = getenv("MGS_GODOT_SCENE_VIEW");
        enabled = setting && strcmp(setting, "1") == 0;
    }
    return enabled && !MgsVideoReferenceRequired();
}

/*
 * First person hides the player's body and everything attached to it, in VR too: the hands
 * show their own models, and more than one native object can be attached at once.
 */
static int HiddenInFirstPerson(const DG_OBJS *objects) {
    return MgsFirstPersonHidesObjects(objects, objects->root);
}

int MgsGodotRetainObjects(const DG_OBJS *objects) {
    return MgsGodotSceneEnabled() && !(objects->flag & DG_FLAG_INVISIBLE) && !HiddenInFirstPerson(objects) &&
        (!objects->group_id || (objects->group_id & DG_CurrentGroupID));
}

static void SceneFailure(const char *reason) {
    fprintf(stderr, "Godot scene protocol: %s\n", reason);
    exit(EXIT_FAILURE);
}

static void StageName(char destination[8]) {
    const char *name = MgsNativeResourceStage();
    if (!name || strlen(name) > 8) SceneFailure("invalid resource stage namespace");
    memset(destination, 0, 8);
    memcpy(destination, name, strlen(name));
}

void MgsGodotRegisterModel(DG_DEF *definition, unsigned identity) {
    Model *entry = NULL;
    for (unsigned i = 0; i < MODEL_LIMIT; ++i) {
        if (models[i].definition == definition) {
            entry = &models[i];
            break;
        }
        if (!entry && !models[i].definition) entry = &models[i];
    }
    if (!entry) SceneFailure("model catalog capacity exceeded");
    entry->definition = definition;
    entry->identity = identity & 0xffffu;
    entry->disc = (uint32_t)MgsSafetyDiscNumber();
    StageName(entry->stage);
    if (definition->n_x_models > PART_LIMIT || definition->n_models < 1)
        SceneFailure("invalid registered model part count");
    for (int part = 0; part < definition->n_x_models; ++part) {
        entry->owner[part] = (unsigned char)part;
    }
    for (int part = 0; part < definition->n_models; ++part) {
        int linked = part;
        for (int count = 0; linked >= 0; ++count) {
            if (count >= PART_LIMIT || linked >= definition->n_x_models)
                SceneFailure("invalid extended model chain");
            const DG_MDL *model = &definition->models[linked];
            entry->owner[linked] = (unsigned char)part;
            linked = model->extend;
        }
    }
}

/*
 * A copy of a registered definition (the s07a mirror reflects Snake and Meryl through one) draws
 * the source model's asset. Forget the copy before its memory is freed.
 */
void MgsGodotRegisterModelCopy(DG_DEF *copy, const DG_DEF *source) {
    const Model *original = FindModel(source);
    if (!original) SceneFailure("model copy references an unregistered model");
    const Model saved = *original;
    MgsGodotRegisterModel(copy, saved.identity);
    Model *entry = FindModel(copy);
    *entry = saved;
    entry->definition = copy;
}

void MgsGodotForgetModel(const DG_DEF *definition) {
    Model *model = FindModel(definition);
    if (model) memset(model, 0, sizeof(*model));
}

void MgsGodotRegisterInstance(DG_OBJS *objects) {
    if (next_instance == UINT32_MAX) SceneFailure("instance identity exhausted");
    for (unsigned i = 0; i < INSTANCE_LIMIT; ++i) {
        if (!instances[i].objects) {
            instances[i] = (Instance){objects, ++next_instance};
            return;
        }
    }
    SceneFailure("instance capacity exceeded");
}

void MgsGodotRemoveInstance(DG_OBJS *objects) {
    MgsGodotRemoveAlarmLight(objects);
    for (unsigned i = 0; i < INSTANCE_LIMIT; ++i) {
        if (instances[i].objects == objects) {
            MgsGodotRetirePalette(&instances[i].colors, instances[i].identity, 1);
            MgsGodotRetirePalette(&instances[i].packets, instances[i].identity, 2);
            MgsGodotRetirePalette(&instances[i].deformation, instances[i].identity, 3);
            MgsGodotRetirePalette(&instances[i].textures, instances[i].identity, 4);
            free(instances[i].shaded);
            instances[i].shaded = NULL;
            instances[i].shaded_faces = 0;
            instances[i].objects = NULL;
            return;
        }
    }
}

static Model *FindModel(const DG_DEF *definition) {
    for (unsigned i = 0; i < MODEL_LIMIT; ++i)
        if (models[i].definition == definition) return &models[i];
    return NULL;
}

static uint32_t PublishDeformation(Instance *instance, uint32_t count) {
    uint32_t size;
    uint64_t version;
    const float *deltas = MgsGodotDeformation(instance->objects->def, &size, &version);
    if (!deltas) return 0;
    if (size != count * 3 * sizeof(float)) SceneFailure("deformation corner count differs from model");
    if (instance->deformation_version != version) {
        MgsGodotPublishPalette(&instance->deformation, instance->identity, 3, deltas, size);
        instance->deformation_version = version;
    }
    return instance->deformation.revision;
}

void MgsGodotRegisterGeneratedModel(DG_DEF *definition, unsigned kind) {
    if (kind != MGS_GODOT_GENERATED_LIGHT && kind != MGS_GODOT_GENERATED_BEAM)
        SceneFailure("unknown generated model kind");
    MgsGodotRegisterModel(definition, 0);
    Model *model = FindModel(definition);
    model->identity = 0x80000000u | kind;
}

unsigned MgsGodotGeneratedKind(const DG_OBJS *objects) {
    const Model *model = FindModel(objects->def);
    return model && (model->identity & 0x80000000u) ? model->identity & 0xffffu : 0;
}

unsigned MgsGodotModelIdentity(const DG_OBJS *objects) {
    const Model *model = FindModel(objects->def);
    if (!model) SceneFailure("model identity references an unregistered model");
    return model->identity;
}

int MgsGodotOwnsPart(DG_OBJS *objects, int part, int buffer_index) {
    const Model *model = FindModel(objects->def);
    if (!model || part < 0 || part >= objects->def->n_x_models)
        SceneFailure("part ownership references an unregistered model");
    if (model->identity & 0x80000000u) return 0;
    if (FindInstance(objects)->live_textures && MgsGodotSelectedMinor() < 33) return 0;
    if (MgsGodotLegacyPart(objects, part)) return 0;
    if (MgsGodotHasCapability(8192) && FindInstance(objects)->appearance.kind) return 1;
    int linked = model->owner[part];
    const POLY_GT4 *packets = objects->objs[linked].packs[buffer_index];
    for (int count = 0; linked >= 0; ++count) {
        if (count >= PART_LIMIT || linked >= objects->def->n_x_models)
            SceneFailure("invalid live model chain");
        const DG_MDL *definition = &objects->def->models[linked];
        for (int face = 0; face < definition->n_faces; ++face) {
            if (!definition->texids[face]) continue;
            if (packets) {
                const unsigned code = packets[face].code, page = packets[face].tpage;
                /* Only a face shaded this frame says how it blends. DG_TransChanl leaves a
                 * culled face's tag at 0, and shade.c then skips it: on a linked part (arms,
                 * legs) its colour words still hold the pointers into the parent's packets,
                 * so the "code" byte is the top byte of an address (0 when the heap is low,
                 * anything when it is not). Judging by it handed soldiers' and Snake's parts
                 * to the native flat-only drawing on some frames: missing or blinking bodies
                 * in the headset. Models are always GT4 packets (opack.c InitPacks), so any
                 * other code is such a leftover too. */
                if (!(packets[face].tag & 0xffffu) || (code & ~3u) != 0x3c) continue;
                if ((page & 0x180) == 0x100) return 0;
                /* PSX subtraction (abr 2): the headset has only the Godot scene, whose
                 * transparent material draws it in its own pass (reference_shader.gd). */
                if ((code & 2) && ((page >> 5) & 3) == 2 && !MgsVrEnabled()) return 0;
            }
        }
        if (packets) packets += definition->n_faces;
        linked = definition->extend;
    }
    return 1;
}

int MgsGodotLegacyPart(DG_OBJS *objects, int part) {
    if (objects->flag & MGS_GODOT_LEGACY_GLOW) return 1;
    const DG_MDL *model = &objects->def->models[part];
    const unsigned shadow = GV_StrCode("shadow");
    if (!model->n_faces || !model->texids) return 0;
    for (int face = 0; face < model->n_faces; ++face)
        if (model->texids[face] != shadow) return 0;
    return 1;
}

/* Original look: the PS1 picture, without the renderer's Godot-only reinterpretations. The
   blob shadows and emitter halos that the 3D path drops are sent as world effects instead
   (mgs_godot_effects.c) and the alarm beacons keep their glow cones. On by default in VR;
   MGS_ORIGINAL_LIGHTING=1 or 0 forces it (the Godot side reads the same variable). */
int MgsGodotOriginalLook(void) {
    static int look = -1;
    if (look < 0) {
        const char *value = getenv("MGS_ORIGINAL_LIGHTING");
        if (value && (strcmp(value, "1") == 0 || strcmp(value, "0") == 0)) look = value[0] == '1';
        else look = MgsVrEnabled() ? 1 : 0;
    }
    return look;
}

/* A part drawn only with the "shadow" texture (Snake's blob shadow, the kage model). */
int MgsGodotShadowModelPart(struct _DG_OBJS *objects, int part) {
    return !(objects->flag & MGS_GODOT_LEGACY_GLOW) && MgsGodotLegacyPart(objects, part);
}

int MgsGodotLegacyShadowPacket(const void *packet, int type) {
    if ((type & 31) != DG_PRIM_POLY_FT4) return 0;
    const DG_TEX *texture = DG_GetTexture(GV_StrCode("shadow"));
    if (!texture->id) return 0;
    const POLY_FT4 *quad = packet;
    return (quad->code & 0xfe) == 0x2e &&
           (quad->tpage & ~0x60) == (texture->tpage & ~0x60) &&
           quad->clut == texture->clut &&
           quad->u0 == texture->off_x && quad->v0 == texture->off_y &&
           quad->u3 == texture->off_x + texture->w &&
           quad->v3 == texture->off_y + texture->h;
}

static void MatrixFloats(float out[12], const MATRIX *matrix) {
    for (unsigned row = 0; row < 3; ++row) {
        for (unsigned column = 0; column < 3; ++column)
            out[row * 4 + column] = matrix->m[row][column] / 4096.0f;
        out[row * 4 + 3] = (float)matrix->t[row];
    }
}

/* Local-to-view in float, from .world and the unadjusted eye. The GTE's fixed-point
   .screen rounds differently every time the native camera moves; rebuilt through the
   Godot camera (the float inverse of eye_inv) it made the stage, doors and props shake
   against each other by a few units. The flat view hides that below a pixel, but in VR
   it shows as trembling doors and as floors poking through footprints and blood. */
static void StableScreen(float out[12], const DG_OBJ *object, const MATRIX *eye) {
    float world[12], view[12], screen[12];
    MatrixFloats(world, &object->world);
    MatrixFloats(view, eye);
    MatrixFloats(screen, &object->screen);
    for (unsigned column = 0; column < 4; ++column)
        screen[4 + column] *= 64.0f / 58.0f;
    float stable[12];
    for (unsigned row = 0; row < 3; ++row)
        for (unsigned column = 0; column < 4; ++column) {
            float value = column == 3 ? view[row * 4 + 3] : 0.0f;
            for (unsigned k = 0; k < 3; ++k)
                value += view[row * 4 + k] * world[k * 4 + column];
            stable[row * 4 + column] = value;
        }
    /* Cinematics change the meaning of .world: keep .screen, the final transform, when
       the two disagree by more than the GTE's rounding. */
    for (unsigned i = 0; i < 12; ++i)
        if (!(fabsf(stable[i] - screen[i]) <= ((i & 3) == 3 ? 64.0f : 16.0f / 4096.0f))) {
            memcpy(out, screen, sizeof(screen));
            return;
        }
    memcpy(out, stable, sizeof(stable));
}

static Instance *FindInstance(const DG_OBJS *objects) {
    for (unsigned i = 0; i < INSTANCE_LIMIT; ++i)
        if (instances[i].objects == objects) return &instances[i];
    SceneFailure("queued object lacks an instance identity");
    return 0;
}

uint32_t MgsGodotGetInstanceId(DG_OBJS *objects) {
    return FindInstance(objects)->identity;
}

void MgsGodotUseLiveTextures(DG_OBJS *objects) {
    FindInstance(objects)->live_textures = 1;
}

void MgsGodotSetCamouflage(DG_OBJS *objects, float amount, unsigned tint) {
    if (!(amount >= 0.0f && amount <= 1.0f)) SceneFailure("invalid camouflage transition");
    Instance *instance = FindInstance(objects);
    instance->appearance.kind = 1;
    instance->appearance.amount = amount;
    instance->appearance.tint = tint & 0xffffffu;
}

void MgsGodotClearCamouflage(DG_OBJS *objects) {
    /*
     * Stealth removed while the stage unloads: Snake's objects may already be gone (the
     * actor order at teardown is not fixed). Nothing is left to clear then.
     */
    for (unsigned i = 0; i < INSTANCE_LIMIT; ++i)
        if (instances[i].objects == objects) {
            memset(&instances[i].appearance, 0, sizeof(instances[i].appearance));
            return;
        }
}

/* MGS_TRACE_PARTS=1: one log line each time a part's Godot visibility changes, with every
   reason that hides it (bit 1 no owner, 2 invisible flag, 4 first-person body, 8 first-person
   part, 16 other group, 32 drawn natively). Diagnoses bodies that vanish only in the headset. */
static unsigned trace_capture;
static void TracePart(Instance *instance, const Model *model, DG_OBJS *objects, unsigned part,
                      unsigned owner, int buffer_index) {
    static int trace = -1;
    if (trace < 0) trace = getenv("MGS_TRACE_PARTS") != NULL;
    if (!trace || part >= PART_LIMIT) return;
    unsigned why = 0;
    if (owner >= (unsigned)objects->n_models) why |= 1;
    if (objects->flag & DG_FLAG_INVISIBLE) why |= 2;
    if (HiddenInFirstPerson(objects)) why |= 4;
    if (MgsFirstPersonHidesPart(objects, (int)owner)) why |= 8;
    if (objects->group_id && !(objects->group_id & DG_CurrentGroupID)) why |= 16;
    if (!MgsGodotOwnsPart(objects, (int)part, buffer_index)) why |= 32;
    if (why == instance->hidden_why[part]) return;
    instance->hidden_why[part] = (unsigned char)why;
    printf("MGS_TRACE_PART capture=%u instance=%u model=%08x part=%u why=%u\n", trace_capture,
           instance->identity, model->identity, part, why);
}

static void AppendScene(uint32_t *bytes, const void *data, uint32_t size) {
    if (size > sizeof(scene_data) - *bytes) SceneFailure("scene snapshot capacity exceeded");
    memcpy(scene_data + *bytes, data, size);
    *bytes += size;
}

static POLY_GT4 *PartPackets(DG_OBJS *objects, const Model *model, int part, int buffer_index) {
    DG_OBJ *owner = &objects->objs[model->owner[part]];
    POLY_GT4 *pack = owner->packs[buffer_index];
    if (pack) {
        while (owner != &objects->objs[part]) {
            pack += owner->n_packs;
            owner = owner->extend;
            if (!owner) SceneFailure("invalid part packet chain");
        }
    }
    return pack;
}

/*
 * A face's colour words are only this frame's lighting when libdg shaded it: DG_TransChanl
 * leaves a culled face (back-facing or outside the PS1 frame) at tag 0 and shade.c skips it,
 * and on linked parts (arms, legs, heads) those words then still hold the pointers into the
 * parent's packets. The original look (VR) lights every face with these colours, so such
 * faces turned black or random and changed every frame: the headset showed soldiers without
 * head and torso and Snake blinking, while the flat picture, which never shows those faces,
 * was right. Such a face keeps the colours and blend of the last frame that shaded it
 * (record = 18 bytes: colours, blend, known).
 */
enum { SHADED_RECORD = 18 };
static unsigned char *LastShaded(Instance *instance, uint32_t faces) {
    if (instance->shaded_faces != faces) {
        free(instance->shaded);
        instance->shaded = calloc(faces ? faces : 1, SHADED_RECORD);
        if (!instance->shaded) SceneFailure("face colour memory exhausted");
        instance->shaded_faces = faces;
    }
    return instance->shaded;
}

static int FaceShaded(const POLY_GT4 *pack) {
    return (pack->tag & 0xffffu) && (pack->code & ~3u) == 0x3c;
}

/*
 * How a face blends when libdg did not shade it this frame. libdg never decides that per
 * frame: InitPacks and DG_ShadeObj make every face of a DG_MODEL_TRANS model
 * semi-transparent, and DG_WriteObjPacketUV writes the texture's tpage (its abr) once; only
 * the colour words, where the code byte lives, are rewritten. A face that the native camera
 * had never shaded used to get blend 0, opaque: the dock water in the opening cutscene showed
 * solid grey patches, and the patches changed as the native camera turned and the
 * ShakeModel waves moved faces in and out of its frame (opaque, then see-through, flicker).
 */
static unsigned ModelBlend(const DG_MDL *definition, int face, const POLY_GT4 *pack) {
    if (!(definition->flag & DG_MODEL_TRANS) || !definition->texids || !definition->texids[face]) return 0;
    const unsigned page = pack ? pack->tpage : DG_GetTexture(definition->texids[face])->tpage;
    return 1 + ((page >> 5) & 3);
}

static void AppendColors(uint32_t *bytes, Instance *instance, const Model *model, int buffer_index) {
    DG_OBJS *objects = instance->objects;
    uint32_t faces = 0;
    for (int part = 0; part < objects->def->n_x_models; ++part) faces += objects->def->models[part].n_faces;
    unsigned char *record = LastShaded(instance, faces);
    /* A face libdg never shaded takes the model's mean lighting of this frame, so a part that
       appears looks lit like the rest of the body instead of black or full bright. */
    unsigned sum[3] = {0}, shaded = 0;
    for (int part = 0; part < objects->def->n_x_models; ++part) {
        const POLY_GT4 *pack = PartPackets(objects, model, part, buffer_index);
        for (int face = 0; pack && face < objects->def->models[part].n_faces; ++face, ++pack) {
            if (!FaceShaded(pack) || (pack->code & 1)) continue;
            const unsigned char *corners[] = {&pack->r0, &pack->r1, &pack->r2, &pack->r3};
            for (int corner = 0; corner < 4; ++corner)
                for (int channel = 0; channel < 3; ++channel) sum[channel] += corners[corner][channel];
            shaded += 4;
        }
    }
    unsigned char mean[3] = {128, 128, 128};
    if (shaded)
        for (int channel = 0; channel < 3; ++channel) mean[channel] = (unsigned char)(sum[channel] / shaded);
    for (int part = 0; part < objects->def->n_x_models; ++part) {
        POLY_GT4 *pack = PartPackets(objects, model, part, buffer_index);
        const int projected = objects->bound_mode && objects->objs[model->owner[part]].bound_mode;
        for (int face = 0; face < objects->def->models[part].n_faces; ++face, record += SHADED_RECORD) {
            unsigned char colors[16] = {0};
            if (pack) {
                if (FaceShaded(pack)) {
                    memcpy(colors, &pack->r0, 3);
                    memcpy(colors + 4, &pack->r1, 3);
                    memcpy(colors + 8, &pack->r3, 3);
                    memcpy(colors + 12, &pack->r2, 3);
                    if (pack->code & 1)
                        for (int corner = 0; corner < 4; ++corner)
                            memset(colors + corner * 4, 128, 3);
                    memcpy(record, colors, 16);
                    record[16] = (pack->code & 2) ? 1 + ((pack->tpage >> 5) & 3) : 0;
                    record[17] = 1;
                } else if (record[17]) {
                    memcpy(colors, record, 16);
                } else {
                    for (int corner = 0; corner < 4; ++corner) memcpy(colors + corner * 4, mean, 3);
                }
                for (int corner = 0; corner < 4; ++corner)
                    colors[corner * 4 + 3] = projected && (pack->tag & 0xffffu) ? 255 : 127;
                ++pack;
            } else {
                /* No packets for this part in this buffer (alpha 0: the mesh keeps its own UVs).
                   The original look used to discard such faces and the colours were 0: whole
                   heads, chests and arms vanished in the Hind cutscene, Snake blinked. */
                if (record[17]) memcpy(colors, record, 16);
                else for (int corner = 0; corner < 4; ++corner) memcpy(colors + corner * 4, mean, 3);
                for (int corner = 0; corner < 4; ++corner) colors[corner * 4 + 3] = 0;
            }
            AppendScene(bytes, colors, sizeof(colors));
        }
    }
}

static void AppendPackets(uint32_t *bytes, Instance *instance, const Model *model, int buffer_index) {
    DG_OBJS *objects = instance->objects;
    const unsigned char *record = instance->shaded;  /* filled by AppendColors this frame */
    for (int part = 0; part < objects->def->n_x_models; ++part) {
        const DG_MDL *definition = &objects->def->models[part];
        const POLY_GT4 *pack = PartPackets(objects, model, part, buffer_index);
        const int raise = objects->objs[model->owner[part]].raise;
        for (int face = 0; face < definition->n_faces; ++face, record += SHADED_RECORD) {
            float packet[4][4] = {{0}};
            /* Blend of a face libdg did not shade this frame: the last frame that shaded it,
               else the model's own (ModelBlend). */
            const unsigned unshaded_blend = record[17] ? record[16] : ModelBlend(definition, face, pack);
            if (!pack)
                for (int corner = 0; corner < 4; ++corner) packet[corner][3] = (float)unshaded_blend;
            if (pack && definition->texids[face]) {
                const DG_TEX *texture = DG_GetTexture(definition->texids[face]);
                const unsigned char u[] = {pack->u0, pack->u1, pack->u3, pack->u2};
                const unsigned char v[] = {pack->v0, pack->v1, pack->v3, pack->v2};
                for (int corner = 0; corner < 4; ++corner) {
                    packet[corner][0] = ((unsigned char)(u[corner] - texture->off_x) + 0.5f) / (texture->w + 1);
                    packet[corner][1] = ((unsigned char)(v[corner] - texture->off_y) + 0.5f) / (texture->h + 1);
                    packet[corner][2] = (unsigned short)((pack->tag & 0xffffu) - raise);
                    packet[corner][3] = FaceShaded(pack) ? ((pack->code & 2) ? 1 + ((pack->tpage >> 5) & 3) : 0) : unshaded_blend;
                }
            }
            AppendScene(bytes, packet, sizeof(packet));
            if (pack) ++pack;
        }
    }
}

static int PartTransparent(DG_OBJS *objects, const Model *model, int part, int buffer_index) {
    const POLY_GT4 *pack = PartPackets(objects, model, part, buffer_index);
    const DG_MDL *definition = &objects->def->models[part];
    /* A semi-transparent model stays transparent when the native camera shades none of its
       faces this frame (looking up from under the dock water, or a part leaving the PS1
       frame): switching the part to the opaque material made it flash solid (ModelBlend). */
    if (!pack || (definition->flag & DG_MODEL_TRANS)) return (definition->flag & DG_MODEL_TRANS) != 0;
    for (int face = 0; face < definition->n_faces; ++face)
        if ((pack[face].tag & 0xffffu) && (pack[face].code & ~3u) == 0x3c && (pack[face].code & 2)) return 1;
    return 0;
}

static uint32_t PublishLiveTextures(uint32_t *bytes, Instance *instance, const Model *model, int buffer_index) {
    if (!instance->live_textures) return 0;
    uint32_t start = *bytes;
    DG_OBJS *objects = instance->objects;
    for (int part = 0; part < objects->def->n_x_models; ++part) {
        const DG_MDL *definition = &objects->def->models[part];
        const POLY_GT4 *pack = PartPackets(objects, model, part, buffer_index);
        for (int face = 0; face < definition->n_faces; ++face) {
            float descriptors[4][4] = {{0}};
            if (pack && definition->texids[face]) {
                const unsigned char u[] = {pack->u0, pack->u1, pack->u3, pack->u2};
                const unsigned char v[] = {pack->v0, pack->v1, pack->v3, pack->v2};
                for (int corner = 0; corner < 4; ++corner) {
                    descriptors[corner][0] = u[corner] + 0.5f;
                    descriptors[corner][1] = v[corner] + 0.5f;
                    descriptors[corner][2] = pack->tpage + 1;
                    descriptors[corner][3] = pack->clut;
                }
            }
            AppendScene(bytes, descriptors, sizeof(descriptors));
            if (pack) ++pack;
        }
    }
    uint32_t revision = MgsGodotPublishPalette(&instance->textures, instance->identity, 4, scene_data + start, *bytes - start);
    *bytes = start;
    return revision;
}

static void AppendPalettes(uint32_t *bytes, Instance *instance, const Model *model, uint32_t count, int buffer_index) {
    if (!count) return;
    uint32_t start = *bytes;
    AppendColors(bytes, instance, model, buffer_index);
    AppendPackets(bytes, instance, model, buffer_index);
    uint32_t revisions[] = {
        MgsGodotPublishPalette(&instance->colors, instance->identity, 1, scene_data + start, count * 4),
        MgsGodotPublishPalette(&instance->packets, instance->identity, 2, scene_data + start + count * 4, count * 16)};
    *bytes = start;
    AppendScene(bytes, revisions, sizeof(revisions));
    if (MgsGodotSelectedMinor() >= 32) {
        uint32_t deformation = PublishDeformation(instance, count);
        AppendScene(bytes, &deformation, sizeof(deformation));
    }
    if (MgsGodotSelectedMinor() >= 33) {
        uint32_t textures = PublishLiveTextures(bytes, instance, model, buffer_index);
        AppendScene(bytes, &textures, sizeof(textures));
    }
}

/* Native time spent building and sending the Godot scene, for the VR timing line (mgs_cadence.c). */
static double capture_us;

double MgsGodotTakeCaptureUs(void) {
    const double elapsed = capture_us;
    capture_us = 0;
    return elapsed;
}

static void CaptureScene(DG_CHANL *channel, int buffer_index);

void MgsGodotCaptureScene(DG_CHANL *channel, int buffer_index) {
    struct timespec started, finished;
    timespec_get(&started, TIME_UTC);
    CaptureScene(channel, buffer_index);
    timespec_get(&finished, TIME_UTC);
    capture_us += (finished.tv_sec - started.tv_sec) * 1e6 + (finished.tv_nsec - started.tv_nsec) / 1e3;
}

static void CaptureScene(DG_CHANL *channel, int buffer_index) {
    MgsGodotPublishContext();
    MgsGodotPublishUi();
    MgsGodotPublishBars();
    MgsGodotPublishSubtitles();
    MgsGodotPublishRadar();
    MgsGodotPublishInventory();
    MgsGodotPublishInventoryActions();
    MgsGodotPublishCodec();
    MgsGodotPublishCodecActions();
    MgsGodotPublishOptions();
    MgsGodotPublishTitle();
    MgsGodotPublishSaveUi();
    MgsGodotPublishActors();
    MgsGodotPublishVr();
    if (!MgsGodotSceneEnabled()) return;
    if (!MgsNativeResourceStage()) {
        if (channel->objs_index) SceneFailure("scene objects exist before stage initialization");
        return;
    }
    struct {
        char stage[8];
        float view[12];
        float projection;
        uint32_t count;
        float horizontal_scale;
    } header = {0};
    _Static_assert(sizeof(header) == 68, "Godot scene header layout");
    StageName(header.stage);
    MatrixFloats(header.view, &channel->eye_inv);
    header.projection = channel->screen;
    header.horizontal_scale = MgsVideoHorizontalScale();
    uint32_t bytes = sizeof(header);
    ++trace_capture;
    for (int index = 0; index < channel->objs_index; ++index) {
        DG_OBJS *objects = channel->queue[index];
        Instance *instance = FindInstance(objects);
        const Model *model = FindModel(objects->def);
        if (!model) SceneFailure("unregistered model definition");
        const unsigned parts = objects->def->n_x_models;
        if (!parts || parts > PART_LIMIT) SceneFailure("invalid model part count");
        struct {
            uint32_t instance, asset;
            char stage[8];
            uint32_t flags, parts, visible_parts, color_count;
        } object = {instance->identity, model->identity, {0}, objects->flag,
                    parts, objects->n_models, 0};
        /* Every generated kind is the same empty compatibility node for Godot. */
        if (model->identity & 0x80000000u) object.asset = 0x80000000u | MGS_GODOT_GENERATED_LIGHT;
        if (!(model->identity & 0x80000000u))
            for (unsigned part = 0; part < parts; ++part)
                object.color_count += objects->def->models[part].n_faces * 4u;
        memcpy(object.stage, model->stage, sizeof(object.stage));
        AppendScene(&bytes, &object, sizeof(object));
        if (MgsGodotHasCapability(256)) AppendScene(&bytes, &model->disc, sizeof(model->disc));
        if (MgsGodotHasCapability(8192)) AppendScene(&bytes, &instance->appearance, sizeof(instance->appearance));
        for (unsigned part = 0; part < parts; ++part) {
            struct { float matrix[12]; uint32_t flags; } state;
            const unsigned owner = model->owner[part];
            StableScreen(state.matrix, &objects->objs[owner], &channel->eye_inv);
            const int active = owner < (unsigned)objects->n_models &&
                !(objects->flag & DG_FLAG_INVISIBLE) &&
                !HiddenInFirstPerson(objects) &&
                !MgsFirstPersonHidesPart(objects, (int)owner) &&
                (!objects->group_id || (objects->group_id & DG_CurrentGroupID)) &&
                MgsGodotOwnsPart(objects, part, buffer_index);
            state.flags = active ? MGS_GODOT_PART_SHADOW | MGS_GODOT_PART_VISIBLE : 0;
            TracePart(instance, model, objects, part, owner, buffer_index);
            if (active && PartTransparent(objects, model, part, buffer_index))
                state.flags |= MGS_GODOT_PART_TRANSPARENT;
            if (MgsGodotSelectedMinor() >= 35)
                state.flags |= (uint32_t)(uint16_t)objects->objs[owner].raise << 16;
            AppendScene(&bytes, &state, sizeof(state));
        }
        AppendPalettes(&bytes, instance, model, object.color_count, buffer_index);
        ++header.count;
    }
    memcpy(scene_data, &header, sizeof(header));
    bytes += MgsGodotAppendEffects(channel, buffer_index, scene_data + bytes, sizeof(scene_data) - bytes);
    bytes += MgsGodotAppendLights(scene_data + bytes, sizeof(scene_data) - bytes);
    MgsGodotQueue(MGS_GODOT_RETAINED_SCENE, scene_data, bytes, NULL, 0);
    MgsGodotPaletteStatistics();
}
