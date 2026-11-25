#include "mgs_vr.h"

#include <assert.h>
#include <math.h>

static MgsVrPose Pose(float fx, float fy, float fz, float sx, float sy)
{
    MgsVrPose pose = {MGS_VR_POSE_VALID | MGS_VR_STICK_ACTIVE, {fx, fy, fz}, {fx, fz}, {sx, sy}};
    return pose;
}

int main(void)
{
    MgsVrPose pose = Pose(0.0f, 0.0f, 1.0f, 0.0f, 1.0f);
    int yaw = -1, pitch = -1;
    unsigned char lx, ly;

    /* Disabled: poses are ignored. */
    MgsVrSetPose(&pose);
    assert(!MgsVrHeadDirection(&yaw, &pitch) && !MgsVrStickBytes(&lx, &ly));

    MgsVrConfigure(1);
    MgsVrSetPose(&pose);
    /* Native yaw follows GV_VecDir2: ratan2(x, z), 4096 per turn. */
    assert(MgsVrHeadDirection(&yaw, &pitch) && yaw == 0 && pitch == 0);
    pose = Pose(1.0f, 0.0f, 0.0f, 0.0f, 0.0f);
    MgsVrSetPose(&pose);
    assert(MgsVrHeadDirection(&yaw, NULL) && yaw == 1024);
    assert(MgsVrMoveDirection(&yaw) && yaw == 1024);
    pose = Pose(0.0f, 0.0f, -1.0f, 0.0f, 0.0f);
    MgsVrSetPose(&pose);
    assert(MgsVrHeadDirection(&yaw, NULL) && yaw == 2048);
    /* Looking up (forward.y > 0) maps to a negative rotate.vx under RotMatrixYXZ. */
    pose = Pose(0.0f, 0.70710678f, 0.70710678f, 0.0f, 0.0f);
    MgsVrSetPose(&pose);
    assert(MgsVrHeadDirection(NULL, &pitch) && pitch == 4096 - 512);

    /* Stick forward is PlayStation "up" (ly = 1). */
    pose = Pose(0.0f, 0.0f, 1.0f, 1.0f, 1.0f);
    MgsVrSetPose(&pose);
    assert(MgsVrStickBytes(&lx, &ly) && lx == 255 && ly == 1);
    pose = Pose(0.0f, 0.0f, 1.0f, 0.0f, -1.0f);
    MgsVrSetPose(&pose);
    assert(MgsVrStickBytes(&lx, &ly) && lx == 128 && ly == 255);

    /* Grenade arc: only with the lob flag, rounded and clamped to a hand throw. */
    {
        int from[3], step[3];

        pose = Pose(0.0f, 0.0f, 1.0f, 0.0f, 0.0f);
        MgsVrSetPose(&pose);
        assert(!MgsVrLob(from, step));
        pose.flags |= MGS_VR_LOB_VALID;
        pose.lob_from[0] = 100.4f; pose.lob_from[1] = 1500.0f; pose.lob_from[2] = -40000.0f;
        pose.lob_step[0] = 0.0f; pose.lob_step[1] = 120.6f; pose.lob_step[2] = 900.0f;
        MgsVrSetPose(&pose);
        assert(MgsVrLob(from, step));
        assert(from[0] == 100 && from[1] == 1500 && from[2] == -32000);
        assert(step[0] == 0 && step[1] == 121 && step[2] == 400);
        pose.lob_step[1] = NAN;
        MgsVrSetPose(&pose);
        assert(!MgsVrLob(from, step) && MgsVrHeadDirection(&yaw, NULL));
    }

    /* Physical lenses: off until asked for, latched; the scope needs the flag and the aim ray. */
    {
        int eye[3] = {0, 0, 0}, facing[2] = {0, 4096};

        MgsVrSetView(MGS_VR_VIEW_GAMEPLAY, eye, facing);
        pose = Pose(0.0f, 0.0f, 1.0f, 0.0f, 0.0f);
        pose.flags |= MGS_VR_AIM_VALID;
        pose.aim[2] = 1.0f;
        MgsVrSetPose(&pose);
        assert(!MgsVrLensEnabled() && !MgsVrScoped());
        pose.flags |= MGS_VR_SCOPED;
        MgsVrSetPose(&pose);
        assert(!MgsVrScoped());
        pose.flags |= MGS_VR_LENS;
        MgsVrSetPose(&pose);
        assert(MgsVrLensEnabled() && MgsVrScoped());
        pose.flags &= ~(MGS_VR_LENS | MGS_VR_SCOPED);
        MgsVrSetPose(&pose);
        assert(MgsVrLensEnabled() && !MgsVrScoped());
        MgsVrSetView(0, eye, facing);
    }

    /* Non-finite poses are rejected. */
    pose = Pose(NAN, 0.0f, 1.0f, 0.5f, 0.5f);
    MgsVrSetPose(&pose);
    assert(!MgsVrHeadDirection(&yaw, NULL) && !MgsVrStickBytes(&lx, &ly));
    return 0;
}
