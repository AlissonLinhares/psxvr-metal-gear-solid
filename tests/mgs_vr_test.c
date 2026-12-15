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
    {
        /* Closed fists (head_flags): each hand's own touch point, only while it is flagged. */
        int point[3] = {0, 0, 0};

        pose = Pose(0.0f, 0.0f, 1.0f, 0.0f, 0.0f);
        pose.flags = MGS_VR_POSE_VALID;
        pose.lob_from[0] = 1000.0f; pose.lob_from[1] = -200.0f; pose.lob_from[2] = 3000.0f;
        pose.lob_step[0] = 1250.4f; pose.lob_step[1] = 100.0f; pose.lob_step[2] = 2800.0f;
        MgsVrSetPose(&pose);
        assert(!MgsVrFist(0, point) && !MgsVrFist(1, point)); /* open hands */
        pose.head_flags = MGS_VR_HEAD_VALID | MGS_VR_FIST_RIGHT;
        MgsVrSetPose(&pose);
        assert(!MgsVrFist(0, point));
        assert(MgsVrFist(1, point) && point[0] == 1250 && point[1] == 100 && point[2] == 2800);
        pose.head_flags = MGS_VR_FIST_LEFT | MGS_VR_FIST_RIGHT;
        MgsVrSetPose(&pose);
        assert(MgsVrFist(0, point) && point[0] == 1000 && point[1] == -200 && point[2] == 3000);
        assert(!MgsVrFist(2, point) && !MgsVrFist(-1, point));
        pose.lob_step[0] = 40000.0f; /* right hand not tracked (off the map) */
        MgsVrSetPose(&pose);
        assert(!MgsVrFist(1, point) && MgsVrFist(0, point));
        pose.flags = MGS_VR_POSE_VALID | MGS_VR_LOB_VALID; /* the points are a grenade arc */
        MgsVrSetPose(&pose);
        assert(!MgsVrFist(0, point));
        pose.flags = 0;
        MgsVrSetPose(&pose);
        assert(!MgsVrFist(0, point));
    }
    {
        /*
         * When a fist strikes (MgsVrFistStrike): reach from the chest, one value per frame.
         * Every motion is written in per mille of the player's eye height (S), then run for a
         * short, a middle and a tall player: the same motion must give the same blows.
         */
        static const int statures[] = {1000, 1400, 1900};
        unsigned which;

        for (which = 0; which < sizeof(statures) / sizeof(statures[0]); ++which)
        {
            const int S = statures[which];
            MgsVrFistTrack track;
            int frame, hits, reach;
#define AT(permille) (S * (permille) / 1000)

            /* A jab from out of reach into his body: one blow, however long it stays in. */
            MgsVrFistReset(&track);
            hits = 0;
            for (frame = 0; frame < 40; ++frame)
            {
                reach = frame < 8 ? AT(150 + frame * 40) : AT(430);
                hits += MgsVrFistStrike(&track, reach, reach >= AT(330), S);
            }
            assert(hits == 1);
            /* The fist already inside him, held still or trembling (2% of the height): nothing. */
            MgsVrFistReset(&track);
            hits = 0;
            for (frame = 0; frame < 120; ++frame)
                hits += MgsVrFistStrike(&track, AT(350 + (frame % 3) * 10 - (frame % 5) * 5), 1, S);
            assert(hits == 0);
            /* Inside him, real short punches (pulled back 15%, out again): one blow each. */
            MgsVrFistReset(&track);
            hits = 0;
            for (frame = 0; frame < 4 * 20; ++frame)
            {
                int phase = frame % 20;

                reach = phase < 10 ? AT(400 - phase * 15) : AT(250 + (phase - 10) * 15);
                hits += MgsVrFistStrike(&track, reach, 1, S);
            }
            assert(hits == 4);
            /*
             * Regression (his report 2026-12-12: "às vezes computa mais de um soco"): the bounce
             * at the end of a punch (back 9%, then on again 9%) is the same punch, not another.
             */
            MgsVrFistReset(&track);
            hits = 0;
            for (frame = 0; frame < 6; ++frame)
                hits += MgsVrFistStrike(&track, AT(250 + frame * 40), 1, S);
            for (frame = 1; frame <= 3; ++frame)
                hits += MgsVrFistStrike(&track, AT(450 - frame * 30), 1, S);
            for (frame = 1; frame <= 3; ++frame)
                hits += MgsVrFistStrike(&track, AT(360 + frame * 30), 1, S);
            for (frame = 0; frame < 20; ++frame)
                hits += MgsVrFistStrike(&track, AT(450), 1, S);
            assert(hits == 1);
            /* A wobble right after the blow (pulled back far, but within 0.2 s): still one. */
            MgsVrFistReset(&track);
            hits = 0;
            for (frame = 0; frame < 6; ++frame)
                hits += MgsVrFistStrike(&track, AT(250 + frame * 40), 1, S);
            for (frame = 1; frame <= 4; ++frame)
                hits += MgsVrFistStrike(&track, AT(450 - frame * 40), 1, S);
            for (frame = 1; frame <= 4; ++frame)
                hits += MgsVrFistStrike(&track, AT(290 + frame * 40), 1, S);
            assert(hits == 1);
            /* A small push (6%) does not strike; resting on him slowly does not either. */
            MgsVrFistReset(&track);
            hits = 0;
            for (frame = 0; frame < 10; ++frame)
                hits += MgsVrFistStrike(&track, AT(300 + frame * 6), 1, S);
            for (frame = 0; frame < 60; ++frame)
                hits += MgsVrFistStrike(&track, AT(360 + frame / 2), 1, S);
            assert(hits == 0);
            /* ...and a quick push from there then does. */
            for (frame = 1; frame <= 4; ++frame)
                hits += MgsVrFistStrike(&track, AT(390 + frame * 30), 1, S);
            assert(hits == 1);
            /* A swing that reaches him still going: the blow lands on touch. */
            MgsVrFistReset(&track);
            hits = 0;
            for (frame = 0; frame < 6; ++frame)
                hits += MgsVrFistStrike(&track, AT(150 + frame * 50), frame == 5, S);
            assert(hits == 1);
            /* A full swing through him and out the other side: one blow. */
            MgsVrFistReset(&track);
            hits = 0;
            for (frame = 0; frame < 12; ++frame)
                hits += MgsVrFistStrike(&track, AT(150 + frame * 40), frame >= 3 && frame <= 7, S);
            assert(hits == 1);
            /* Bursty poses (the same point for 3 frames, then a jump): one blow per punch. */
            MgsVrFistReset(&track);
            hits = 0;
            for (frame = 0; frame < 2 * 36; ++frame)
            {
                int step = (frame % 36) / 3; /* 12 steps: 6 out, 6 back */

                reach = step < 6 ? AT(200 + step * 40) : AT(440 - (step - 6) * 40);
                hits += MgsVrFistStrike(&track, reach, 1, S);
            }
            assert(hits == 2);
            /* The fist opens (or tracking is lost) after a blow: the next closed push strikes. */
            MgsVrFistReset(&track);
            hits = MgsVrFistStrike(&track, AT(200), 1, S) + MgsVrFistStrike(&track, AT(300), 1, S);
            assert(hits == 1);
            MgsVrFistStrike(&track, -1, 0, S);
            hits = MgsVrFistStrike(&track, AT(300), 1, S) + MgsVrFistStrike(&track, AT(400), 1, S);
            assert(hits == 1);
            /* Pulling back out of him never strikes. */
            MgsVrFistReset(&track);
            hits = 0;
            for (frame = 0; frame < 10; ++frame)
                hits += MgsVrFistStrike(&track, AT(450 - frame * 30), 1, S);
            assert(hits == 0);
            {
                /*
                 * Swing sound (his ask 2026-12-13: the punch sound always, also on a miss):
                 * exactly one sound per punch, in the air, landing, or reaching him late; one
                 * blow per punch that touches him.
                 */
                MgsVrFistTrack hit, swing;
                int sounds = 0, blows = 0, out, punch;

                /* Three punches in the air: three sounds, no blow. */
                MgsVrFistReset(&hit);
                MgsVrFistReset(&swing);
                for (frame = 0; frame < 3 * 30; ++frame)
                {
                    int phase = frame % 30;

                    reach = phase < 8 ? AT(150 + phase * 40) : phase < 16 ? AT(430 - (phase - 8) * 35) : AT(150);
                    out = MgsVrFistStep(&hit, &swing, reach, 0, S);
                    sounds += (out & MGS_VR_FIST_SOUND) != 0;
                    blows += (out & MGS_VR_FIST_HIT) != 0;
                }
                assert(sounds == 3 && blows == 0);
                /* Punches that reach him late (the swing starts in the air): one sound, one blow each. */
                for (punch = 0; punch < 2; ++punch)
                {
                    MgsVrFistReset(&hit);
                    MgsVrFistReset(&swing);
                    sounds = blows = 0;
                    for (frame = 0; frame < 3 * 30; ++frame)
                    {
                        int phase = frame % 30;
                        int body = punch ? AT(250) : AT(400); /* he is near (touched early) or far (late) */

                        reach = phase < 8 ? AT(150 + phase * 40) : phase < 16 ? AT(430 - (phase - 8) * 35) : AT(150);
                        out = MgsVrFistStep(&hit, &swing, reach, reach >= body, S);
                        sounds += (out & MGS_VR_FIST_SOUND) != 0;
                        blows += (out & MGS_VR_FIST_HIT) != 0;
                    }
                    assert(sounds == 3 && blows == 3);
                }
                /* The bounce at the end of a punch: one sound. Trembling: none. */
                MgsVrFistReset(&hit);
                MgsVrFistReset(&swing);
                sounds = 0;
                for (frame = 0; frame < 6; ++frame)
                    sounds += (MgsVrFistStep(&hit, &swing, AT(250 + frame * 40), 0, S) & MGS_VR_FIST_SOUND) != 0;
                for (frame = 1; frame <= 3; ++frame)
                    sounds += (MgsVrFistStep(&hit, &swing, AT(450 - frame * 30), 0, S) & MGS_VR_FIST_SOUND) != 0;
                for (frame = 1; frame <= 3; ++frame)
                    sounds += (MgsVrFistStep(&hit, &swing, AT(360 + frame * 30), 0, S) & MGS_VR_FIST_SOUND) != 0;
                for (frame = 0; frame < 120; ++frame)
                    sounds += (MgsVrFistStep(&hit, &swing, AT(450 + (frame % 3) * 10 - (frame % 5) * 5), 0, S) & MGS_VR_FIST_SOUND) != 0;
                assert(sounds == 1);
            }
#undef AT
        }
        {
            /* Sizes are relative: a jab that is big for a short player is small for a tall one. */
            MgsVrFistTrack track;
            int frame, short_hits = 0, tall_hits = 0;

            MgsVrFistReset(&track);
            for (frame = 0; frame < 10; ++frame)
                short_hits += MgsVrFistStrike(&track, 300 + frame * 10, 1, 1000); /* 10 cm in 10 frames */
            MgsVrFistReset(&track);
            for (frame = 0; frame < 10; ++frame)
                tall_hits += MgsVrFistStrike(&track, 300 + frame * 10, 1, 1900);
            assert(short_hits == 1 && tall_hits == 0);
        }
        {
            /* The player's eye height: standing samples settle it, crouching barely moves it. */
            int stature = 0, frame;

            assert(MgsVrStature(&stature, 0) == MGS_VR_STATURE_DEFAULT);
            for (frame = 0; frame < 200; ++frame)
                MgsVrStature(&stature, 1700);
            assert(stature >= 1690 && stature <= 1700);
            for (frame = 0; frame < 60; ++frame) /* a second of crouching */
                MgsVrStature(&stature, 1000);
            assert(stature >= 1500);
            for (frame = 0; frame < 60; ++frame)
                MgsVrStature(&stature, 1700);
            assert(stature >= 1690);
            for (frame = 0; frame < 3000; ++frame) /* a short player, after a tall default */
                MgsVrStature(&stature, 1100);
            assert(stature >= 1100 && stature <= 1130);
            MgsVrStature(&stature, 9000); /* garbage (stale floor) */
            MgsVrStature(&stature, -500);
            assert(stature >= 1100 && stature <= 1130);
        }
        {
            /*
             * Across the layers, as game/camera.c runs it: the reply's fist bit and touch point
             * (MgsVrSetPose) -> MgsVrFist -> reach from the chest -> MgsVrFistStrike, once per
             * game frame, with the pose updated only every other frame (pipelined replies).
             */
            MgsVrFistTrack track, swing;
            int frame, hits = 0, sounds = 0, point[3];
            const int chest[3] = {0, 1100, 0}, stature = 1400;
            const int guard_front = 450; /* his body starts 45 units in front of the chest */

            MgsVrFistReset(&track);
            MgsVrFistReset(&swing);
            pose = Pose(0.0f, 0.0f, 1.0f, 0.0f, 0.0f);
            pose.flags = MGS_VR_POSE_VALID;
            for (frame = 0; frame < 3 * 40; ++frame)
            {
                int phase = frame % 40, z;

                /* Three punches: out from 20 to 60 cm-ish over 10 frames, back over 10, rest. */
                z = phase < 10 ? 250 + phase * 35 : phase < 20 ? 600 - (phase - 10) * 35 : 250;
                if (frame % 2 == 0)
                {
                    pose.head_flags = MGS_VR_HEAD_VALID | MGS_VR_FIST_RIGHT;
                    pose.lob_from[0] = 40000.0f; /* left hand untracked */
                    pose.lob_step[0] = 0.0f;
                    pose.lob_step[1] = (float)chest[1];
                    pose.lob_step[2] = (float)z;
                    MgsVrSetPose(&pose);
                }
                if (MgsVrFist(1, point))
                {
                    int dz = point[2] - chest[2], dy = point[1] - chest[1];
                    int reach = (int)sqrt((double)dz * dz + (double)dy * dy);

                    int out = MgsVrFistStep(&track, &swing, reach, point[2] >= guard_front, stature);

                    hits += (out & MGS_VR_FIST_HIT) != 0;
                    sounds += (out & MGS_VR_FIST_SOUND) != 0;
                }
                else
                    MgsVrFistStep(&track, &swing, -1, 0, stature);
                assert(!MgsVrFist(0, point));
            }
            assert(hits == 3 && sounds == 3);
            /* The same punches with nobody in front: three sounds, no blow. */
            MgsVrFistReset(&track);
            MgsVrFistReset(&swing);
            hits = sounds = 0;
            for (frame = 0; frame < 3 * 40; ++frame)
            {
                int phase = frame % 40;

                pose.lob_step[2] = (float)(phase < 10 ? 250 + phase * 35 : phase < 20 ? 600 - (phase - 10) * 35 : 250);
                MgsVrSetPose(&pose);
                if (MgsVrFist(1, point))
                {
                    int out = MgsVrFistStep(&track, &swing, point[2] - chest[2], 0, stature);

                    hits += (out & MGS_VR_FIST_HIT) != 0;
                    sounds += (out & MGS_VR_FIST_SOUND) != 0;
                }
            }
            assert(hits == 0 && sounds == 3);
        }
    }
    {
        /* Dual wield (vr_dual.c): worn mask, the second gun, its shots and its own barrel. */
        float direction[3] = {0.0f, 0.0f, 0.0f};
        int at[3] = {0, 0, 0};
        int eye[3] = {0, 0, 0};
        int facing[2] = {0, 4096};

        pose = Pose(0.0f, 0.0f, 1.0f, 0.0f, 0.0f);
        pose.flags = MGS_VR_POSE_VALID;
        pose.flags = MGS_VR_POSE_VALID | MGS_VR_AIM_VALID;
        pose.aim[0] = 1.0f; pose.hand[0] = 10.0f;
        pose.worn = (1u << 7) | (1u << 8) | (1u << 30); /* gas mask, armour, a bit past the items */
        pose.second_weapon = 0;
        pose.second_shots = 3;
        pose.second_aim[2] = 1.0f;
        pose.second_hand[0] = 500.4f; pose.second_hand[1] = -100.0f; pose.second_hand[2] = 99999.0f;
        MgsVrSetView(MGS_VR_VIEW_GAMEPLAY, eye, facing);
        MgsVrSetPose(&pose);
        assert(MgsVrWornMask() == ((1u << 7) | (1u << 8)));
        assert(MgsVrSecondWeapon() == 0);
        assert(MgsVrSecondAimRay(direction, at) && direction[2] == 1.0f && at[0] == 500 && at[1] == -100 && at[2] == 32000);
        /* Rounds of several replies read at once add up (capped), and are taken once. */
        MgsVrSetPose(&pose);
        assert(MgsVrTakeSecondShots() == 6 && MgsVrTakeSecondShots() == 0);
        pose.second_shots = 7;
        MgsVrSetPose(&pose);
        MgsVrSetPose(&pose);
        assert(MgsVrTakeSecondShots() == MGS_VR_SECOND_SHOTS_MAX);
        pose.second_shots = 1000; /* garbage */
        MgsVrSetPose(&pose);
        assert(MgsVrTakeSecondShots() == 0);
        /* The main ray is the first hand's, unless the second gun is the one firing. */
        assert(MgsVrAimRay(direction, at) && direction[0] == 1.0f && at[0] == 10);
        MgsVrAimSecond(1);
        assert(MgsVrAimRay(direction, at) && direction[2] == 1.0f && at[0] == 500);
        MgsVrAimSecond(0);
        assert(MgsVrAimRay(direction, at) && direction[0] == 1.0f);
        /* A broken barrel, no gun, or no gameplay view: no second gun, no rounds. */
        pose.second_shots = 2;
        pose.second_aim[2] = NAN;
        MgsVrSetPose(&pose);
        assert(MgsVrSecondWeapon() == -1 && !MgsVrSecondAimRay(direction, at));
        pose.second_aim[2] = 0.1f; /* too short to be a direction */
        MgsVrSetPose(&pose);
        assert(MgsVrSecondWeapon() == -1);
        pose.second_aim[2] = 1.0f;
        pose.second_weapon = -1;
        MgsVrSetPose(&pose);
        assert(MgsVrSecondWeapon() == -1 && MgsVrTakeSecondShots() == 0);
        pose.second_weapon = 9;
        pose.second_shots = 1;
        MgsVrSetPose(&pose);
        MgsVrSetView(0, eye, facing);
        assert(MgsVrSecondWeapon() == -1 && MgsVrTakeSecondShots() == 0);
        MgsVrSetView(MGS_VR_VIEW_GAMEPLAY, eye, facing);
        pose.flags = 0;
        MgsVrSetPose(&pose);
        assert(MgsVrWornMask() == 0 && MgsVrSecondWeapon() == -1);
        MgsVrSetView(0, eye, facing);
    }
    return 0;
}
