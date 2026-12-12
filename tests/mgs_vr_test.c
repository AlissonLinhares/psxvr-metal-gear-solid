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

    /* Room-scale jump: asked once, taken a run step per frame, capped at 1.2 m in all. */
    {
        int dx = 0, dz = 0, steps = 0, total = 0;

        pose = Pose(0.0f, 0.0f, 1.0f, 0.0f, 0.0f);
        pose.flags = MGS_VR_POSE_VALID;
        pose.shift[0] = 0.0f; pose.shift[1] = 3000.0f;
        MgsVrSetPose(&pose);
        pose.shift[1] = 0.0f;
        while (MgsVrTakeBodyShift(&dx, &dz))
        {
            assert(dx == 0 && dz > 0 && dz <= 100);
            total += dz;
            ++steps;
            MgsVrSetPose(&pose);
        }
        assert(steps == 12 && total == 1200);
        /* The stick walking drops the rest of a jump. */
        pose.shift[1] = 500.0f;
        MgsVrSetPose(&pose);
        assert(MgsVrTakeBodyShift(&dx, &dz) && dz == 100);
        pose.shift[1] = 0.0f;
        pose.flags |= MGS_VR_STICK_ACTIVE;
        MgsVrSetPose(&pose);
        assert(!MgsVrTakeBodyShift(&dx, &dz));
    }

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

    /* Flying missile for the launcher's display. */
    {
        int at[3] = {1, 2, 3}, way[3] = {0, 0, 4096}, got[3], got_way[3];

        assert(!MgsVrGetMissile(got, got_way));
        MgsVrSetMissile(at, way);
        assert(MgsVrGetMissile(got, got_way) && got[2] == 3 && got_way[2] == 4096);
        MgsVrSetMissile(NULL, NULL);
        assert(!MgsVrGetMissile(got, got_way));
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
        {
            float direction[3];
            int   position[3], zoom;

            assert(!MgsVrLensRay(direction, position, &zoom) && !MgsVrTakeShutter());
            pose.flags |= MGS_VR_LENS_RAY | MGS_VR_SHUTTER;
            pose.lob_from[0] = 12.0f; pose.lob_from[1] = -34.0f; pose.lob_from[2] = 56.0f;
            pose.lob_step[0] = 0.0f; pose.lob_step[1] = 0.0f; pose.lob_step[2] = 640.0f;
            MgsVrSetPose(&pose);
            assert(MgsVrLensRay(direction, position, &zoom) && zoom == 640 && direction[2] == 1.0f);
            assert(position[0] == 12 && position[1] == -34 && position[2] == 56);
            assert(MgsVrTakeShutter() && !MgsVrTakeShutter());
            pose.flags |= MGS_VR_LOB_VALID;
            MgsVrSetPose(&pose);
            assert(!MgsVrLensRay(direction, position, &zoom) && MgsVrTakeShutter());
            pose.flags &= ~(MGS_VR_LENS_RAY | MGS_VR_SHUTTER | MGS_VR_LOB_VALID);
        }
        pose.flags &= ~(MGS_VR_LENS | MGS_VR_SCOPED);
        MgsVrSetPose(&pose);
        assert(MgsVrLensEnabled() && !MgsVrScoped());
        MgsVrSetView(0, eye, facing);
    }

    /* Non-finite poses are rejected. */
    pose = Pose(NAN, 0.0f, 1.0f, 0.5f, 0.5f);
    MgsVrSetPose(&pose);
    assert(!MgsVrHeadDirection(&yaw, NULL) && !MgsVrStickBytes(&lx, &ly));
    /* Scripted scenes take the lenses away and give them back. */
    pose.flags |= MGS_VR_LENS;
    MgsVrSetPose(&pose);
    assert(MgsVrLensEnabled());
    MgsVrSetScripted(1);
    assert(!MgsVrLensEnabled() && MgsVrLensOption());
    MgsVrSetScripted(0);
    assert(MgsVrLensEnabled());

    /* Effects: only during the gameplay view, queued in order, six per exchange. */
    {
        const short at[3] = {1, -2, 3}, back[3] = {4, 5, 6};
        MgsVrFx fx[MGS_VR_EFFECTS];
        int index;

        MgsVrSetView(0, NULL, NULL);
        MgsVrEffect(MGS_VR_FX_BLAST, at, NULL);
        assert(MgsVrTakeEffects(fx) == 0);
        MgsVrSetView(MGS_VR_VIEW_GAMEPLAY, NULL, NULL);
        MgsVrEffect(MGS_VR_FX_BLAST, at, NULL);
        for (index = 0; index < 40; ++index)
            MgsVrEffect(MGS_VR_FX_IMPACT, at, back);
        assert(MgsVrTakeEffects(fx) == 6 && fx[0].kind == MGS_VR_FX_BLAST && fx[0].position[1] == -2 && fx[0].back[0] == 0);
        assert(fx[5].kind == MGS_VR_FX_IMPACT && fx[5].back[2] == 6);
        for (index = 0; index < 3; ++index)
            assert(MgsVrTakeEffects(fx) == 6);
        assert(MgsVrTakeEffects(fx) == 0);
    }
    {
        /* Stun flash and item texts: kept for the tick they were noted and the next only. */
        unsigned tint = 0;
        short item[3] = {100, -200, 300};
        MgsVrLabel labels[MGS_VR_LABELS];
        int key, other;

        MgsVrNoteTint(250, 260, -5, 1, 10);
        assert(MgsVrGetTint(&tint, 11) && tint == (250u | 255u << 8 | 0u << 16 | 1u << 24));
        assert(!MgsVrGetTint(&tint, 12) && !MgsVrGetTint(&tint, 9));
        MgsVrNoteLabel(&key, item, "RATION", 200, 200, 200, 0, 20);
        MgsVrNoteLabel(&key, item, "FULL", 255, 48, 48, 0, 21);
        MgsVrNoteLabel(&other, item, "A VERY LONG ITEM MESSAGE TEXT", 1, 2, 3, 1, 21);
        assert(MgsVrGetLabels(labels, 21) == 2);
        assert(labels[0].text[0] == 'F' && labels[0].color == (255u | 48u << 8 | 48u << 16) && labels[0].position[1] == -200);
        assert(labels[1].style == 1 && labels[1].text[MGS_VR_LABEL_TEXT - 1] == 0);
        assert(MgsVrGetLabels(labels, 23) == 0);
    }
    {
        /* Hands touching items: sent in the grenade arc's place, never while an arc or a lens is aimed. */
        const short box[3] = {1000, -200, 3000};
        int points[MGS_VR_HANDS * 3];

        pose = Pose(0.0f, 0.0f, 1.0f, 0.0f, 0.0f);
        pose.flags = MGS_VR_POSE_VALID;
        pose.lob_from[0] = 1e6f; pose.lob_from[1] = 1e6f; pose.lob_from[2] = 1e6f; /* left not tracked */
        pose.lob_step[0] = 1250.0f; pose.lob_step[1] = 100.0f; pose.lob_step[2] = 2800.0f;
        MgsVrSetPose(&pose);
        assert(MgsVrHandPoints(points) == 1 && points[0] == 1250 && points[1] == 100 && points[2] == 2800);
        assert(MgsVrHandTouches(box, 300, 450));
        assert(!MgsVrHandTouches(box, 200, 450) && !MgsVrHandTouches(box, 300, 250));
        pose.lob_from[0] = 1000.0f; pose.lob_from[1] = -200.0f; pose.lob_from[2] = 3000.0f;
        MgsVrSetPose(&pose);
        assert(MgsVrHandPoints(points) == 2 && points[3] == 1250 && MgsVrHandTouches(box, 10, 10));
        pose.flags |= MGS_VR_LOB_VALID;
        MgsVrSetPose(&pose);
        assert(MgsVrHandPoints(points) == 0 && !MgsVrHandTouches(box, 300, 450));
        pose.flags = MGS_VR_POSE_VALID | MGS_VR_LENS_RAY;
        MgsVrSetPose(&pose);
        assert(!MgsVrHandTouches(box, 300, 450));
        pose.flags = MGS_VR_POSE_VALID;
        pose.lob_step[1] = NAN;
        MgsVrSetPose(&pose);
        assert(MgsVrHandPoints(points) == 1 && points[0] == 1000);
        pose.flags = 0;
        MgsVrSetPose(&pose);
        assert(MgsVrHandPoints(points) == 0);
    }
    {
        /* Headset position for the wall check: only when flagged, finite and inside the map's range. */
        int head[3] = {0, 0, 0};

        pose = Pose(0.0f, 0.0f, 1.0f, 0.0f, 0.0f);
        pose.flags = MGS_VR_POSE_VALID;
        pose.head[0] = 1200.4f; pose.head[1] = 1650.0f; pose.head[2] = -800.6f;
        MgsVrSetPose(&pose);
        assert(!MgsVrHeadPosition(head)); /* not flagged: an older renderer, or no tracking */
        pose.head_flags = MGS_VR_HEAD_VALID;
        MgsVrSetPose(&pose);
        assert(MgsVrHeadPosition(head) && head[0] == 1200 && head[1] == 1650 && head[2] == -801);
        pose.head[1] = NAN;
        MgsVrSetPose(&pose);
        assert(!MgsVrHeadPosition(head));
        pose.head[1] = 40000.0f;
        MgsVrSetPose(&pose);
        assert(!MgsVrHeadPosition(head));
        pose.head[1] = 1650.0f;
        pose.flags = 0;
        MgsVrSetPose(&pose);
        assert(!MgsVrHeadPosition(head)); /* no pose at all */
    }
    return 0;
}
