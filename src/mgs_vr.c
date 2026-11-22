#include "mgs_vr.h"

#include <math.h>
#include <stdio.h>
#include <string.h>

#define VR_PI 3.14159265358979323846f

static int enabled;
static MgsVrPose pose;
static unsigned view_flags;
static int view_eye[3];
static int view_facing[2];

void MgsVrConfigure(int requested)
{
    enabled = requested != 0;
    memset(&pose, 0, sizeof(pose));
    view_flags = 0;
    if (enabled)
        puts("[native] VR head tracking and smooth locomotion enabled.");
}

int MgsVrEnabled(void)
{
    return enabled;
}

static int Finite(float value)
{
    return value == value && value > -1e6f && value < 1e6f;
}

static float Clamp(float value, float low, float high)
{
    return value < low ? low : value > high ? high : value;
}

void MgsVrSetPose(const MgsVrPose *next)
{
    unsigned index;

    if (!enabled || !next)
        return;
    pose = *next;
    for (index = 0; index < 3; ++index)
        if (!Finite(pose.forward[index]))
            pose.flags = 0;
    for (index = 0; index < 2; ++index)
    {
        if (!Finite(pose.move[index]) || !Finite(pose.stick[index]))
            pose.flags = 0;
        pose.stick[index] = Clamp(pose.stick[index], -1.0f, 1.0f);
    }
    if (pose.forward[0] * pose.forward[0] + pose.forward[2] * pose.forward[2] < 1e-6f)
        pose.flags &= ~MGS_VR_POSE_VALID;
}

int MgsVrGetPose(MgsVrPose *out)
{
    if (!enabled || !(pose.flags & MGS_VR_POSE_VALID))
        return 0;
    if (out)
        *out = pose;
    return 1;
}

void MgsVrSetView(unsigned flags, const int eye[3], const int facing[2])
{
    view_flags = flags;
    if (eye)
        memcpy(view_eye, eye, sizeof(view_eye));
    if (facing)
        memcpy(view_facing, facing, sizeof(view_facing));
}

void MgsVrGetView(unsigned *flags, int eye[3], int facing[2])
{
    if (flags)
        *flags = view_flags;
    if (eye)
        memcpy(eye, view_eye, sizeof(view_eye));
    if (facing)
        memcpy(facing, view_facing, sizeof(view_facing));
}

/* Native angles: 4096 per turn, yaw = ratan2(x, z) as in GV_VecDir2. */
static int Angle(float y, float x)
{
    return (int)lrintf(atan2f(y, x) * 2048.0f / VR_PI) & 4095;
}

int MgsVrHeadDirection(int *yaw, int *pitch)
{
    float horizontal;

    if (!MgsVrGetPose(NULL))
        return 0;
    horizontal = sqrtf(pose.forward[0] * pose.forward[0] + pose.forward[2] * pose.forward[2]);
    if (yaw)
        *yaw = Angle(pose.forward[0], pose.forward[2]);
    /* RotMatrixYXZ maps rotate.vx to forward.y = -sin(vx). */
    if (pitch)
        *pitch = Angle(-pose.forward[1], horizontal);
    return 1;
}

int MgsVrMoveDirection(int *yaw)
{
    if (!MgsVrGetPose(NULL))
        return 0;
    if (pose.move[0] * pose.move[0] + pose.move[1] * pose.move[1] < 1e-6f)
        return MgsVrHeadDirection(yaw, NULL);
    if (yaw)
        *yaw = Angle(pose.move[0], pose.move[1]);
    return 1;
}

static unsigned char StickByte(float value)
{
    int byte = (int)lrintf(128.0f + value * 127.0f);
    return (unsigned char)(byte < 0 ? 0 : byte > 255 ? 255 : byte);
}

int MgsVrStickBytes(unsigned char *lx, unsigned char *ly)
{
    if (!enabled || !(pose.flags & MGS_VR_STICK_ACTIVE))
        return 0;
    if (lx)
        *lx = StickByte(pose.stick[0]);
    /* PlayStation sticks report 0 at full up. */
    if (ly)
        *ly = StickByte(-pose.stick[1]);
    return 1;
}
