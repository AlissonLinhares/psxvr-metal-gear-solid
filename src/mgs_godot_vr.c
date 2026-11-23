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
 *                   floor height, body position (x, z), held weapon/item scene instance
 *   Godot -> native: schema, pose flags, head forward (3), move reference (2), stick (2),
 *                   room-scale body shift (2), right-hand aim (3) and muzzle (3)
 * Both directions use native world axes; Godot converts to and from its own space.
 */
typedef struct {
    uint32_t schema, flags;
    int32_t eye[3];
    int32_t facing[2];
    int32_t floor;
    int32_t body[2];
    uint32_t held_instance;
} VrState;

typedef struct {
    uint32_t schema, flags;
    float forward[3];
    float move[2];
    float stick[2];
    float shift[2];
    float aim[3];
    float hand[3];
} VrReply;

_Static_assert(sizeof(VrState) == 44 && sizeof(VrReply) == 68, "VR wire layout");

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
    state.flags = flags;
    MgsGodotRequest(MGS_GODOT_VR, &state, sizeof(state), sizeof(VrReply), ReceivePose);
}
