#include "mgs_native.h"
#include "mgs_godot_vr.h"
#include "mgs_vr.h"
#include "transport.h"
#include "game/game.h"
#include <psyz/input.h>
#include <stdio.h>
#include <stdint.h>
#include <string.h>

/*
 * Wire layout (protocol command MGS_GODOT_VR):
 *   native -> Godot: schema, view flags, native eye (x, y, z), Snake facing (x, z) * 4096,
 *                   floor height, body position (x, z), held weapon/item scene instance,
 *                   weapon, magazine, magazine size, total ammo, grabbable guards (count + 4 centres), stance
 *   Godot -> native: schema, pose flags, head forward (3), move reference (2), stick (2),
 *                   room-scale body shift (2), right-hand aim (3) and muzzle (3), grab facing (2), punch fist (3),
 *                   requests: weapon, item, use item, magazine count (-2 = none)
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
} VrReply;

_Static_assert(sizeof(VrState) == 120 && sizeof(VrReply) == 104, "VR wire layout");

/* Scene captures can repeat before the next exchange (loading); keep one request in flight. */
static int pending;

static void ReceivePose(const void *data)
{
    VrReply reply;
    MgsVrPose pose = {0};

    pending = 0;
    memcpy(&reply, data, sizeof(reply));
    if (reply.schema != 1)
    {
        MgsVrSetPose(&pose);
        return;
    }
    pose.flags = reply.flags;
    memcpy(pose.forward, reply.forward, sizeof(pose.forward));
    memcpy(pose.move, reply.move, sizeof(pose.move));
    memcpy(pose.stick, reply.stick, sizeof(pose.stick));
    memcpy(pose.shift, reply.shift, sizeof(pose.shift));
    memcpy(pose.aim, reply.aim, sizeof(pose.aim));
    memcpy(pose.hand, reply.hand, sizeof(pose.hand));
    memcpy(pose.face, reply.face, sizeof(pose.face));
    memcpy(pose.punch, reply.punch, sizeof(pose.punch));
    memcpy(pose.requests, reply.requests, sizeof(pose.requests));
    MgsVrSetPose(&pose);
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
    FollowControllerPort();
    if (pending)
        return;
    pending = 1;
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
    state.stance = (GM_PlayerStatus & PLAYER_GROUND) ? 2 : (GM_PlayerStatus & PLAYER_SQUAT) ? 1 : 0;
    state.item = GM_Item;
    if (GM_GameLevel < 0)
        flags |= MGS_VR_VIEW_VERY_EASY;
    state.flags = flags;
    MgsGodotRequest(MGS_GODOT_VR, &state, sizeof(state), sizeof(VrReply), ReceivePose);
}
