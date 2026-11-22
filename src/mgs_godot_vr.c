#include "mgs_godot_vr.h"
#include "mgs_vr.h"
#include "transport.h"
#include <stdint.h>
#include <string.h>

/*
 * Wire layout (protocol command MGS_GODOT_VR):
 *   native -> Godot: schema, view flags, native eye (x, y, z), Snake facing (x, z) * 4096
 *   Godot -> native: schema, pose flags, head forward (3), move reference (2), stick (2)
 * Both directions use native world axes; Godot converts to and from its own space.
 */
typedef struct {
    uint32_t schema, flags;
    int32_t eye[3];
    int32_t facing[2];
    uint32_t reserved;
} VrState;

typedef struct {
    uint32_t schema, flags;
    float forward[3];
    float move[2];
    float stick[2];
} VrReply;

_Static_assert(sizeof(VrState) == 32 && sizeof(VrReply) == 36, "VR wire layout");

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
    MgsVrSetPose(&pose);
}

void MgsGodotPublishVr(void)
{
    VrState state = {.schema = 1};
    unsigned flags;

    if (!MgsVrEnabled() || pending)
        return;
    pending = 1;
    MgsVrGetView(&flags, state.eye, state.facing);
    state.flags = flags;
    MgsGodotRequest(MGS_GODOT_VR, &state, sizeof(state), sizeof(VrReply), ReceivePose);
}
