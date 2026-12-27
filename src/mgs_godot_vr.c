#include "mgs_native.h"
#include "mgs_godot_vr.h"
#include "mgs_vr.h"
#include "mgs_vr_record.h"
#include "mgs_bonus_items.h"
#include "mgs_vr_m60.h"
#include "mgs_vr_ride.h"
#include "mgs_vr_headshot.h"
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

/* target.c: g_extern.h only declares them under MGS_NATIVE, which this target does not set. */
extern int GM_HeadshotBoxes(int (*corners)[24], int max);
extern void GM_RememberHeads(int picture);
extern void GM_SetSeenHeads(int picture);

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
 *                   scrolling wall textures: 8 x (texture id | offset << 16 | rows << 24), 0 = empty,
 *                   head against the map (CheckHeadWall): flags (MGS_VR_WALL_*), the head position tested (3),
 *                   from it to the nearest wall at head height (x, z),
 *                   second-hand firearm (MgsVrSecondWeapon): its total ammunition and magazine size,
 *                   escape jeep (mgs_vr_ride.h): 1 = eye, facing and body are the seat's, and how far
 *                   the world went past the jeep this frame (3),
 *                   Stinger lock: half the side of the game's square (0 = no lock), target centre (3),
 *                   gas over the view: colour at the middle (rgb | 1 << 24, 0 = none) and at the rim,
 *                   head shot boxes (debugging picture): count, then 16 x 8 corners (3)
 *   Godot -> native: schema, pose flags, head forward (3), move reference (2), stick (2),
 *                   room-scale body shift (2), right-hand aim (3) and muzzle (3), grab facing (2), punch fist (3),
 *                   requests: weapon, item, use item, magazine count (-2 = none),
 *                   grenade release point (3) and velocity per game frame (3),
 *                   head flags (MGS_VR_HEAD_VALID, closed fists MGS_VR_FIST_*) and headset position (3),
 *                   worn items (bit per item id), second-hand firearm (weapon id + 1, 0 = none), rounds it
 *                   fired, its barrel direction (3) and muzzle (3)
 * Both directions use native world axes; Godot converts to and from its own space.
 */
#define HEAD_BOXES 16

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
    uint32_t wall;                    /* MGS_VR_WALL_*: the headset against the map (CheckHeadWall) */
    int32_t wall_head[3];             /* the headset position that was tested */
    int32_t wall_near[2];             /* from wall_head to the nearest wall at head height (x, z) */
    int32_t second_ammo;              /* the second-hand firearm's total rounds (GM_Weapons) */
    int32_t second_max;               /* its magazine with the chambered round; 0 = no second firearm */
    int32_t ride;                     /* the eye, facing and body are the jeep seat's (mgs_vr_ride.h) */
    int32_t ride_scroll[3];           /* the world's step past the jeep in this frame (tunnel road) */
    int32_t lock;                     /* Stinger: half side of the locked target's square; 0 = no lock */
    int32_t lock_at[3];               /* its centre */
    uint32_t gas[2];                  /* MgsVrGetGas: middle colour | 1 << 24, rim colour; 0 = none */
    int32_t head_count;               /* head shot boxes (GM_HeadshotBoxes), drawn by vr_head_boxes.gd */
    int32_t heads[HEAD_BOXES][24];
} VrState;

/* The line from Snake to the headset crosses a wall, a floor or a closed door. */
#define MGS_VR_WALL_BLOCKED 1u
/* wall_near holds the nearest wall within WALL_NEAR_RADIUS of the headset. */
#define MGS_VR_WALL_NEAR 2u
/* How far around the headset walls are looked for (native units, ~30 cm). */
#define WALL_NEAR_RADIUS 300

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
    uint32_t head_flags;
    float head[3];
    uint32_t worn;          /* MgsVrWornMask: bit id = item id on beside GM_Item */
    int32_t second_weapon;  /* weapon id + 1 (FA-MAS request bit kept), 0 = none: older replays send zeros */
    uint32_t second_shots;
    float second_aim[3];
    float second_hand[3];
} VrReply;

/* The reply fills the transport's whole deferred result buffer (MGS_GODOT_REPLY_WORDS). */
_Static_assert(sizeof(MgsVrLabel) == 44 && sizeof(VrState) == 2236 && sizeof(VrReply) == 180 &&
                   sizeof(VrReply) == MGS_GODOT_REPLY_WORDS * sizeof(uint32_t),
               "VR wire layout");
/* vr_wall_blackout.gd reads the head-against-map result at bytes 624..647. */
_Static_assert(offsetof(VrState, wall) == 624 && offsetof(VrState, wall_near) == 640, "VR wall offset");
/* vr_rig.gd reads the jeep seat at bytes 656..671. */
_Static_assert(offsetof(VrState, ride) == 656 && offsetof(VrState, ride_scroll) == 660, "VR ride offset");
/* vr_rig.gd reads the Stinger's locked target at bytes 672..687. */
_Static_assert(offsetof(VrState, lock) == 672 && offsetof(VrState, lock_at) == 676, "VR lock offset");
/* vr_overlays.gd reads the gas at bytes 688..695. */
_Static_assert(offsetof(VrState, gas) == 688, "VR gas offset");
/* vr_head_boxes.gd reads the head shot boxes from byte 696 on. */
_Static_assert(offsetof(VrState, head_count) == 696 && offsetof(VrState, heads) == 700, "VR head box offset");
/* vr_rig.gd reads the stage fog at byte 588. */
_Static_assert(offsetof(VrState, fog) == 588, "VR fog offset");
/* vr_rig.gd reads the scrolling wall textures at bytes 592..623. */
_Static_assert(offsetof(VrState, tex_scroll) == 592 && MGS_VR_TEX_SCROLLS == 8, "VR texture scroll offset");

/* Scene captures can repeat before the next exchange (loading); keep one request in flight. */
static int pending;
/* Pictures sent so far, for the head shots (GM_RememberHeads). */
static int pictures;

static void ReceivePose(const void *data)
{
    VrReply reply;
    MgsVrPose pose = {0};

    if (pending > 0)
        --pending;
    GM_SetSeenHeads(MgsHeadshotSeenPicture(pictures, pending));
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
    pose.head_flags = reply.head_flags;
    memcpy(pose.head, reply.head, sizeof(pose.head));
    pose.worn = reply.worn;
    pose.second_weapon = reply.second_weapon > 0 ? reply.second_weapon - 1 : -1;
    pose.second_shots = reply.second_shots;
    memcpy(pose.second_aim, reply.second_aim, sizeof(pose.second_aim));
    memcpy(pose.second_hand, reply.second_hand, sizeof(pose.second_hand));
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
 * The player's real head against the map: the headset view rides on Snake, but the head can
 * lean or walk away from him, and the native collision only ever stops Snake. Two lines from
 * Snake to the headset are checked against walls, floors and closed doors (dynamic segments):
 * level from his body at head height (walls, crates, desks) and from his eye (floors and
 * ceilings). Either one crossing means the head is behind or inside something; the headset
 * then goes black (vr_wall_blackout.gd). The nearest wall around the head is sent as well, so
 * the headset can follow the head towards it between native frames. Walls that do not stop
 * Snake (HZD_SEG_NO_COLLIDE) are ignored, as for his own movement.
 */
static uint32_t CheckHeadWall(unsigned flags, const int32_t eye[3], int32_t tested[3], int32_t nearest[2])
{
    HZD_HDL *hzd;
    SVECTOR  head, from, near[2];
    int      position[3];

    if (!(flags & MGS_VR_VIEW_GAMEPLAY) || (flags & MGS_VR_VIEW_TORTURE) || !GM_PlayerControl ||
        !GM_PlayerControl->map || !(hzd = GM_PlayerControl->map->hzd) || !MgsVrHeadPosition(position))
        return 0;
    head.vx = ClampShort(position[0]);
    head.vy = ClampShort(position[1]);
    head.vz = ClampShort(position[2]);
    tested[0] = head.vx;
    tested[1] = head.vy;
    tested[2] = head.vz;
    from.vx = GM_PlayerControl->mov.vx;
    from.vy = head.vy;
    from.vz = GM_PlayerControl->mov.vz;
    if ((from.vx != head.vx || from.vz != head.vz) &&
        HZD_OnlineHazardCheck(hzd, &from, &head, HZD_CHK_ALL, HZD_SEG_NO_COLLIDE))
        return MGS_VR_WALL_BLOCKED;
    from.vx = ClampShort(eye[0]);
    from.vy = ClampShort(eye[1]);
    from.vz = ClampShort(eye[2]);
    if ((from.vx != head.vx || from.vy != head.vy || from.vz != head.vz) &&
        HZD_OnlineHazardCheck(hzd, &from, &head, HZD_CHK_ALL, HZD_SEG_NO_COLLIDE))
        return MGS_VR_WALL_BLOCKED;
    if (!HZD_NearHazardCheck(hzd, &head, WALL_NEAR_RADIUS, HZD_CHK_SEGMENT, HZD_SEG_NO_COLLIDE))
        return 0;
    HZD_GetNearVector(near);
    nearest[0] = near[0].vx;
    nearest[1] = near[0].vz;
    return MGS_VR_WALL_NEAR;
}

/*
 * The target the Stinger's sight holds (thing/sgtrect3.c), for the display on the VR model. Returns
 * half the side of the square the game draws around it, 0 without a lock. The pointer outlives the
 * sight, so it only counts with the Stinger in hand.
 */
static int StingerLock(int at[3])
{
    extern TARGET *target_800BDF00;
    const TARGET  *target = target_800BDF00;
    int            half;

    if (GM_Weapon != WP_Stinger || !target)
        return 0;
    at[0] = target->center.vx;
    at[1] = target->center.vy;
    at[2] = target->center.vz;
    half = target->size.vy * 3 / 5;
    return half < 500 ? 500 : half;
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
    /*
     * Pipelined frames answer each pose a few presents later (transport.c FRAMES_AHEAD); keep one
     * request per frame in flight then, and a single one otherwise (repeated loading captures).
     */
    if (pending >= (MgsGodotFramePipelining() ? 6 : 1))
        return;
    ++pending;
    ++pictures;
    int body[3];

    MgsVrGetView(&flags, state.eye, state.facing);
    MgsVrGetBody(body);
    state.body[0] = body[0];
    state.floor = body[1];
    state.body[1] = body[2];
    if (flags & MGS_VR_VIEW_GAMEPLAY)
    {
        /* On the escape jeep: the seat of the very frame captured below. The camera actor (which
         * set the view above) runs before the jeep's, so its eye is one frame behind the jeep. */
        int     eye[3], facing, scroll[3];
        SVECTOR direction;

        if (MgsVrRideSeat(GV_Time, eye, &facing, scroll))
        {
            state.ride = 1;
            memcpy(state.eye, eye, sizeof(state.eye));
            state.body[0] = eye[0];
            state.body[1] = eye[2];
            GV_DirVec2(facing, 4096, &direction);
            state.facing[0] = direction.vx;
            state.facing[1] = direction.vz;
            memcpy(state.ride_scroll, scroll, sizeof(state.ride_scroll));
        }
    }
    state.held_instance = MgsVrTakeHeldInstance();
    state.weapon = GM_Weapon;
    state.magazine = GM_Magazine;
    state.magazine_max = GM_MagazineMax;
    state.ammo = GM_Weapon >= 0 ? GM_Weapons[GM_Weapon] : 0;
    {
        extern int MgsVrMainMagazine(int *ammo, int *loaded);
        int ammo, loaded, full = MgsVrMainMagazine(&ammo, &loaded);

        /* A firearm: its full load with the chambered round, whatever GM_MagazineMax says now. */
        if (full)
        {
            state.magazine = loaded;
            state.magazine_max = full;
            state.ammo = ammo;
        }
    }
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
    /* VERY EASY: the FA-MAS slot is the MP5 SD. With all weapons (any difficulty) both rifles. */
    if (GM_GameLevel < 0 || MgsBothRiflesOffered(GM_GameLevel))
        flags |= MGS_VR_VIEW_VERY_EASY | (MgsBothRiflesOffered(GM_GameLevel) ? MGS_VR_VIEW_BOTH_RIFLES : 0) |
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
    if (!MgsVrGetGas(state.gas, GV_Time))
        state.gas[0] = state.gas[1] = 0;
    state.label_count = MgsVrGetLabels(state.labels, GV_Time);
    state.fog = MgsVrGetFog();
    MgsVrGetTexScroll(state.tex_scroll);
    if (MgsVrTortureScene(GV_Time))
        flags |= MGS_VR_VIEW_TORTURE_SCENE;
    if (MgsVrBoss())
        flags |= MGS_VR_VIEW_BOSS;
    {
        extern int bakudan_count_8009F42C; /* charges set (bullet/bakudan.c) */

        if (bakudan_count_8009F42C > 0)
            flags |= MGS_VR_VIEW_C4_SET;
    }
    /* The M60 in the hands (all weapons, the M60T1 box or the escape jeep: mgs_vr_m60.h). */
    flags |= MgsVrM60ViewFlags(GV_Time);
    /* The PAL key's shape exactly as the game keeps it (menu/item.c: warms and cools with the
     * room temperature GM_EnvironTemp); the VR card shows the same one. */
    if (GM_ShapeKeyState == 1 || GM_ShapeKeyState == 2)
        flags |= (unsigned)GM_ShapeKeyState << MGS_VR_VIEW_PAL_SHIFT;
    state.wall = CheckHeadWall(flags, state.eye, state.wall_head, state.wall_near);
    {
        extern int MgsVrSecondMagazine(int weapon, int *ammo);
        int ammo = 0;

        state.second_max = MgsVrSecondMagazine(MgsVrSecondWeapon(), &ammo);
        state.second_ammo = ammo;
    }
    if (flags & MGS_VR_VIEW_GAMEPLAY)
    {
        state.lock = StingerLock(state.lock_at);
        /* After this frame's poses: the same matrices the scene is captured with just below. */
        state.head_count = GM_HeadshotBoxes(state.heads, HEAD_BOXES);
        GM_RememberHeads(pictures);
    }
    state.flags = flags;
    MgsGodotRequest(MGS_GODOT_VR, &state, sizeof(state), sizeof(VrReply), ReceivePose);
}
