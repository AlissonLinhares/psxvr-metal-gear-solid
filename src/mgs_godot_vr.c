#include "mgs_native.h"
#include "mgs_godot_vr.h"
#include "mgs_vr.h"
#include "mgs_vr_record.h"
#include "mgs_bonus_items.h"
#include "mgs_game_options.h"
#include "transport.h"
#include "game/game.h"
#include "libhzd/libhzd.h"
#include "libgv/libgv.h"
#include <psyz/input.h>
#include <stdio.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

/*
 * Wire layout (protocol command MGS_GODOT_VR):
 *   native -> Godot: schema, view flags (MGS_VR_VIEW_*), native eye (x, y, z), Snake facing (x, z) * 4096,
 *                   floor height, body position (x, z), held weapon/item scene instance,
 *                   weapon, magazine, magazine size, total ammo, grabbable guards (count + 4 centres), stance,
 *                   item, grenade arc hit point (3) and frames | kind,
 *                   flying Nikita missile: alive, position (3), forward (3) * 4096,
 *                   effects started: count, then 6 x kind, position (3), back along the shot (3),
 *                   mines: count, then 4 x position (3), nearest to Snake first,
 *                   torture panel (MGS_VR_VIEW_TORTURE): life, life maximum, time left, round length,
 *                   whole-screen flash (rgb | mode << 24), labels: count, then 4 x position (3), colour,
 *                   style, text (24 bytes, NUL-terminated), stage depth fog (start | width << 8 | 1 << 16),
 *                   scrolling wall textures: 8 x (texture id | offset << 16 | rows << 24), 0 = empty
 *   Godot -> native: schema, pose flags, head forward (3), move reference (2), stick (2),
 *                   room-scale body shift (2), right-hand aim (3) and muzzle (3), grab facing (2), punch fist (3),
 *                   requests: weapon, item, use item, magazine count (-2 = none),
 *                   grenade release point (3) and velocity per game frame (3)
 * Both directions use native world axes; Godot converts to and from its own space.
 */
typedef struct {
    uint32_t schema, flags;
    int32_t eye[3];
    int32_t facing[2];
    int32_t floor;
    int32_t body[2];
    uint32_t held_instance;
    int32_t weapon, magazine, magazine_max, ammo;
    int32_t target_count;
    int32_t targets[MGS_VR_TARGETS * 3];
    uint32_t stance; /* 0 standing, 1 crouching, 2 crawling */
    int32_t item;    /* equipped item (GM_Item) */
    int32_t lob_land[3]; /* where the aimed grenade arc first hits the map */
    int32_t lob_hit;     /* 0 no hit; else frames to the hit | (1 floor, 2 wall) << 16 */
    int32_t missile_alive, missile[3], missile_forward[3];
    int32_t effect_count;
    MgsVrFx effects[MGS_VR_EFFECTS];
    int32_t mine_count;
    int32_t mines[MGS_VR_MINES * 3]; /* nearest mines to Snake (mine detector) */
    int32_t torture[4];              /* Ocelot's torture: life, life maximum, time left, round length */
    uint32_t tint;                   /* whole-screen flash: r | g << 8 | b << 16 | mode << 24; 0 = none */
    int32_t label_count;
    MgsVrLabel labels[MGS_VR_LABELS]; /* texts printed beside objects (item names, "FULL") */
    uint32_t fog;                     /* stage depth fog: start | width << 8 | 1 << 16; 0 = none */
    uint32_t tex_scroll[MGS_VR_TEX_SCROLLS]; /* wall textures rotated in VRAM (takabe/tex_scrl.c) */
} VrState;

typedef struct {
    uint32_t schema, flags;
    float forward[3];
    float move[2];
    float stick[2];
    float shift[2];
    float aim[3];
    float hand[3];
    float face[2];
    float punch[3];
    int32_t requests[4];
    float lob_from[3];
    float lob_step[3];
} VrReply;

/* The reply fills the transport's whole deferred result buffer (32 words). */
_Static_assert(sizeof(MgsVrLabel) == 44 && sizeof(VrState) == 624 && sizeof(VrReply) == 128, "VR wire layout");
/* vr_rig.gd reads the stage fog at byte 588. */
_Static_assert(offsetof(VrState, fog) == 588, "VR fog offset");
/* vr_rig.gd reads the scrolling wall textures at bytes 592..623. */
_Static_assert(offsetof(VrState, tex_scroll) == 592 && MGS_VR_TEX_SCROLLS == 8, "VR texture scroll offset");

/* Scene captures can repeat before the next exchange (loading); keep one request in flight. */
static int pending;

static void ReceivePose(const void *data)
{
    VrReply reply;
    MgsVrPose pose = {0};

    if (pending > 0)
        --pending;
    memcpy(&reply, data, sizeof(reply));
    if (reply.schema != 1)
    {
        MgsVrSetPose(&pose);
        return;
    }
    pose.flags = reply.flags;
    MgsVrRecordAudio(reply.flags & MGS_VR_RECORD ? (reply.flags >> 16) & 0x3fffu : 0u);
    MgsGameOptionsSetHolsteredCard((reply.flags & MGS_VR_CARD_HOLSTERED) != 0);
    MgsGameOptionsSetHolsteredHandkerchief((reply.flags & MGS_VR_HANDKERCHIEF_HOLSTERED) != 0);
    memcpy(pose.forward, reply.forward, sizeof(pose.forward));
    memcpy(pose.move, reply.move, sizeof(pose.move));
    memcpy(pose.stick, reply.stick, sizeof(pose.stick));
    memcpy(pose.shift, reply.shift, sizeof(pose.shift));
    memcpy(pose.aim, reply.aim, sizeof(pose.aim));
    memcpy(pose.hand, reply.hand, sizeof(pose.hand));
    memcpy(pose.face, reply.face, sizeof(pose.face));
    memcpy(pose.punch, reply.punch, sizeof(pose.punch));
    memcpy(pose.requests, reply.requests, sizeof(pose.requests));
    pose.requests[0] = MgsFamasRequest(pose.requests[0]);
    memcpy(pose.lob_from, reply.lob_from, sizeof(pose.lob_from));
    memcpy(pose.lob_step, reply.lob_step, sizeof(pose.lob_step));
    MgsVrSetPose(&pose);
}

static short ClampShort(int value)
{
    return (short)(value < -32767 ? -32767 : value > 32767 ? 32767 : value);
}

/*
 * The aimed grenade arc, stepped exactly like bullet/tenage.c moves a thrown grenade
 * (position += step, then step.vy -= 16, once per game frame), checked against the map's
 * floors and walls segment by segment. The headset draws the dotted arc up to this point.
 */
#define LOB_FRAMES 150

static int32_t PredictLob(int32_t land[3])
{
    int     from[3], step[3], frame;
    SVECTOR a, b;
    HZD_HDL *hzd;

    if (!MgsVrLob(from, step) || !GM_PlayerControl || !GM_PlayerControl->map)
        return 0;
    hzd = GM_PlayerControl->map->hzd;
    if (!hzd)
        return 0;
    a.vx = ClampShort(from[0]);
    a.vy = ClampShort(from[1]);
    a.vz = ClampShort(from[2]);
    for (frame = 1; frame <= LOB_FRAMES; ++frame)
    {
        b.vx = ClampShort(a.vx + step[0]);
        b.vy = ClampShort(a.vy + step[1]);
        b.vz = ClampShort(a.vz + step[2]);
        if (HZD_OnlineHazardCheck(hzd, &a, &b, HZD_CHK_ALL, HZD_SEG_NO_COLLIDE))
        {
            HZD_GetOnlinePoint(&b);
            land[0] = b.vx;
            land[1] = b.vy;
            land[2] = b.vz;
            return frame | ((HZD_HAZARD_IS_WALL(HZD_GetOnlineHazard()) ? 2 : 1) << 16);
        }
        if (b.vx == a.vx + step[0] && b.vy == a.vy + step[1] && b.vz == a.vz + step[2])
            a = b;
        else
            return 0; /* left the map's coordinate range */
        step[1] -= MGS_VR_LOB_GRAVITY;
    }
    return 0;
}

/*
 * Psycho Mantis reads the controller in port 1 until it is moved to port 2. VR has no
 * physical port to swap, so follow the game's own "second controller available" state:
 * swap while Mantis listens for port 2, and swap back as soon as the fight ends.
 */
static void FollowControllerPort(void)
{
    const int wanted = (GM_PlayerStatus & PLAYER_SECOND_AVAILABLE) != 0;

    if ((Psyz_PadsHostPort(0) != 0) == wanted)
        return;
    Psyz_PadsSetHostPortSwap(wanted);
    MgsVrSetPadSlot(wanted);
    printf("[vr] Controller moved to port %d automatically.\n", wanted + 1);
}

void MgsGodotPublishVr(void)
{
    VrState state = {.schema = 1};
    unsigned flags;

    if (!MgsVrEnabled())
        return;
    /* VR: do not hold the native game clock on each FRAME reply (see transport.h). */
    if (!MgsGodotFramePipelining())
        MgsGodotSetFramePipelining(true);
    FollowControllerPort();
    /*
     * Pipelined frames answer each pose a few presents later (transport.c FRAMES_AHEAD); keep one
     * request per frame in flight then, and a single one otherwise (repeated loading captures).
     */
    if (pending >= (MgsGodotFramePipelining() ? 6 : 1))
        return;
    ++pending;
    int body[3];

    MgsVrGetView(&flags, state.eye, state.facing);
    MgsVrGetBody(body);
    state.body[0] = body[0];
    state.floor = body[1];
    state.body[1] = body[2];
    state.held_instance = MgsVrTakeHeldInstance();
    state.weapon = GM_Weapon;
    state.magazine = GM_Magazine;
    state.magazine_max = GM_MagazineMax;
    state.ammo = GM_Weapon >= 0 ? GM_Weapons[GM_Weapon] : 0;
    state.target_count = MgsVrGetTargets(state.targets);
    state.stance = (GM_PlayerStatus & (PLAYER_GROUND | PLAYER_INTRUDE)) ? 2 : (GM_PlayerStatus & PLAYER_SQUAT) ? 1 : 0;
    state.item = GM_Item;
    state.lob_hit = PredictLob(state.lob_land);
    state.missile_alive = MgsVrGetMissile(state.missile, state.missile_forward);
    state.effect_count = MgsVrTakeEffects(state.effects);
    {
        int near[3] = {0, 0, 0};

        if (GM_PlayerControl)
        {
            near[0] = GM_PlayerControl->mov.vx;
            near[1] = GM_PlayerControl->mov.vy;
            near[2] = GM_PlayerControl->mov.vz;
        }
        state.mine_count = MgsVrGetMines(state.mines, near, GV_Time);
    }
    if (GM_GameLevel < 0)
        flags |= MGS_VR_VIEW_VERY_EASY | (MgsAllWeaponsEnabled() ? MGS_VR_VIEW_BOTH_RIFLES : 0) |
                 (MgsFamasIsMp5(GM_GameLevel) ? 0 : MGS_VR_VIEW_FAMAS);
    if ((GM_GameStatus & STATE_TAKING_PHOTO) && MgsVrLensEnabled())
        flags |= MGS_VR_VIEW_PHOTO;
    if (GM_TranquilizerTimer > 0)
        flags |= MGS_VR_VIEW_CALM;
    if (GM_SilencerFlag == 0)
        flags |= MGS_VR_VIEW_SUPPRESSED;
    if (MgsVrUnderwater(GV_Time))
        flags |= MGS_VR_VIEW_UNDERWATER;
    if (flags & MGS_VR_VIEW_TORTURE)
        MgsVrGetTortureHud(state.torture);
    if (!MgsVrGetTint(&state.tint, GV_Time))
        state.tint = 0;
    state.label_count = MgsVrGetLabels(state.labels, GV_Time);
    state.fog = MgsVrGetFog();
    MgsVrGetTexScroll(state.tex_scroll);
    if (MgsVrTortureScene(GV_Time))
        flags |= MGS_VR_VIEW_TORTURE_SCENE;
    state.flags = flags;
    MgsGodotRequest(MGS_GODOT_VR, &state, sizeof(state), sizeof(VrReply), ReceivePose);
}
