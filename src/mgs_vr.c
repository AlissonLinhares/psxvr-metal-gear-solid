#include "mgs_vr.h"

#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define VR_PI 3.14159265358979323846f
/*
 * Room-scale jumps: the renderer asks once for the whole way under the player's head; the
 * game takes it in steps no longer than a run step, one per frame, so the normal near-wall
 * collision (game/control.c CheckNear) handles every step. One long step only had its first
 * wall checked: at corners Snake ended inside the second wall and got stuck there.
 */
#define VR_SHIFT_STEP 100.0f
/* A jump never goes further than this (1.2 m). */
#define VR_SHIFT_MAX 1200.0f
/* Poses a jump may wait for the game to take it before the rest is dropped. */
#define VR_SHIFT_MAX_AGE 45

static int enabled;
static MgsVrPose pose;
static unsigned view_flags;
static int view_eye[3];
static int view_facing[2];
static int pad_slot;
static float shift_left[2];
static int shift_age;
static int body[3];
static unsigned held_instance;
static unsigned events;
static int throw_frames;
static int lens;
static int scripted_scene;
static int shutter_frames;
static int use_pending;
static int missile_alive, missile_position[3], missile_forward[3];
static int targets[MGS_VR_TARGETS * 3];
static int target_count;
static MgsVrFx effects[24];
static int effect_count;
static int requests[4] = {MGS_VR_KEEP, MGS_VR_KEEP, MGS_VR_KEEP, MGS_VR_KEEP};
/* Second-hand firearm: rounds received and not yet fired by the game; its ray while it fires. */
static int second_pending;
static int aim_second;

void MgsVrConfigure(int requested)
{
    enabled = requested != 0;
    memset(&pose, 0, sizeof(pose));
    view_flags = 0;
    lens = 0;
    scripted_scene = 0;
    shutter_frames = 0;
    use_pending = 0;
    missile_alive = 0;
    effect_count = 0;
    second_pending = 0;
    aim_second = 0;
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
    if (pose.flags & MGS_VR_LENS)
        lens = 1;
    if (pose.flags & MGS_VR_SHUTTER)
        shutter_frames = 6;
    if (pose.flags & MGS_VR_USE)
        use_pending = 1;
    for (index = 0; index < 3; ++index)
        if (!Finite(pose.forward[index]) || !Finite(pose.aim[index]) || !Finite(pose.hand[index]))
            pose.flags = 0;
    for (index = 0; index < 2; ++index)
    {
        if (!Finite(pose.move[index]) || !Finite(pose.stick[index]) || !Finite(pose.shift[index]))
            pose.flags = 0;
        pose.stick[index] = Clamp(pose.stick[index], -1.0f, 1.0f);
    }
    if (pose.forward[0] * pose.forward[0] + pose.forward[2] * pose.forward[2] < 1e-6f)
        pose.flags &= ~MGS_VR_POSE_VALID;
    /*
     * Room-scale: a new jump replaces what is left of the last one. The stick walking, an
     * invalid pose or a jump left over for too long (menus, pauses) drop the rest.
     */
    if (pose.flags != 0 && (pose.shift[0] != 0.0f || pose.shift[1] != 0.0f))
    {
        float length = sqrtf(pose.shift[0] * pose.shift[0] + pose.shift[1] * pose.shift[1]);
        float keep = length > VR_SHIFT_MAX ? VR_SHIFT_MAX / length : 1.0f;

        shift_left[0] = pose.shift[0] * keep;
        shift_left[1] = pose.shift[1] * keep;
        shift_age = 0;
    }
    else if (pose.flags == 0 || (pose.flags & MGS_VR_STICK_ACTIVE) || ++shift_age > VR_SHIFT_MAX_AGE)
    {
        shift_left[0] = shift_left[1] = 0.0f;
    }
    events |= pose.flags & (MGS_VR_MAG_EJECT | MGS_VR_MAG_INSERT | MGS_VR_PUNCHED);
    /*
     * Second-hand rounds add up: with frame pipelining the game may read several replies in one
     * go and keep only the newest pose, but every round the hand fired must leave the gun.
     */
    if (pose.second_weapon >= 0 && pose.second_shots > 0 && pose.second_shots <= MGS_VR_SECOND_SHOTS_MAX)
    {
        second_pending += (int)pose.second_shots;
        if (second_pending > MGS_VR_SECOND_SHOTS_MAX)
            second_pending = MGS_VR_SECOND_SHOTS_MAX;
    }
    for (index = 0; index < 3; ++index)
        if (!Finite(pose.second_aim[index]) || !Finite(pose.second_hand[index]))
            pose.second_weapon = -1;
    if (pose.second_aim[0] * pose.second_aim[0] + pose.second_aim[1] * pose.second_aim[1] +
            pose.second_aim[2] * pose.second_aim[2] < 0.25f)
        pose.second_weapon = -1;
    if (pose.flags & MGS_VR_THROW)
        throw_frames = 20;
    for (index = 0; index < 4; ++index)
        if (pose.requests[index] != MGS_VR_KEEP)
            requests[index] = pose.requests[index];
    for (index = 0; index < 3; ++index)
    {
        if (!Finite(pose.punch[index]))
            pose.punch[index] = 0.0f;
        if (!Finite(pose.lob_from[index]) || !Finite(pose.lob_step[index]))
            pose.flags &= ~(MGS_VR_LOB_VALID | MGS_VR_LENS_RAY);
        if (!Finite(pose.head[index]) || pose.head[index] < -32000.0f || pose.head[index] > 32000.0f)
            pose.head_flags &= ~MGS_VR_HEAD_VALID;
    }
}

int MgsVrHeadPosition(int head[3])
{
    unsigned index;

    if (!MgsVrGetPose(NULL) || !(pose.head_flags & MGS_VR_HEAD_VALID))
        return 0;
    for (index = 0; index < 3; ++index)
        head[index] = (int)lrintf(pose.head[index]);
    return 1;
}

int MgsVrLob(int from[3], int step[3])
{
    unsigned index;

    if (!MgsVrGetPose(NULL) || !(pose.flags & MGS_VR_LOB_VALID))
        return 0;
    for (index = 0; index < 3; ++index)
    {
        if (from)
            from[index] = (int)lrintf(Clamp(pose.lob_from[index], -32000.0f, 32000.0f));
        /* A hand throw, not a cannon: at most 400 units (40 cm) per game frame. */
        if (step)
            step[index] = (int)lrintf(Clamp(pose.lob_step[index], -400.0f, 400.0f));
    }
    return 1;
}

int MgsVrHandPoints(int points[MGS_VR_HANDS * 3])
{
    const float *hands[MGS_VR_HANDS];
    unsigned     hand, axis;
    int          count = 0;

    if (!MgsVrGetPose(NULL) || (pose.flags & (MGS_VR_LOB_VALID | MGS_VR_LENS_RAY)))
        return 0;
    hands[0] = pose.lob_from;
    hands[1] = pose.lob_step;
    for (hand = 0; hand < MGS_VR_HANDS; ++hand)
    {
        for (axis = 0; axis < 3; ++axis)
            if (!Finite(hands[hand][axis]) || hands[hand][axis] > 32000.0f || hands[hand][axis] < -32000.0f)
                break;
        if (axis < 3)
            continue; /* not tracked */
        for (axis = 0; axis < 3; ++axis)
            points[count * 3 + axis] = (int)lrintf(hands[hand][axis]);
        ++count;
    }
    return count;
}

int MgsVrFist(int hand, int point[3])
{
    const float *source;
    unsigned     axis;

    if (hand < 0 || hand >= MGS_VR_HANDS || !MgsVrGetPose(NULL) ||
        (pose.flags & (MGS_VR_LOB_VALID | MGS_VR_LENS_RAY)) ||
        !(pose.head_flags & (hand ? MGS_VR_FIST_RIGHT : MGS_VR_FIST_LEFT)))
        return 0;
    source = hand ? pose.lob_step : pose.lob_from;
    for (axis = 0; axis < 3; ++axis)
        if (!Finite(source[axis]) || source[axis] > 32000.0f || source[axis] < -32000.0f)
            return 0;
    for (axis = 0; axis < 3; ++axis)
        point[axis] = (int)lrintf(source[axis]);
    return 1;
}

void MgsVrFistReset(MgsVrFistTrack *track)
{
    memset(track, 0, sizeof(*track));
}

int MgsVrStature(int *stature, int sample)
{
    if (*stature <= 0)
        *stature = MGS_VR_STATURE_DEFAULT;
    if (sample >= MGS_VR_STATURE_MIN && sample <= MGS_VR_STATURE_MAX)
        *stature += sample > *stature ? (sample - *stature + 15) / 16 : (sample - *stature - 255) / 256;
    return *stature;
}

int MgsVrFistStrike(MgsVrFistTrack *track, int reach, int touching, int stature)
{
    int push, need, retract;

    if (reach < 0)
    {
        MgsVrFistReset(track);
        return 0;
    }
    if (track->count == MGS_VR_FIST_FRAMES)
    {
        memmove(track->reach, track->reach + 1, sizeof(track->reach) - sizeof(track->reach[0]));
        --track->count;
    }
    track->reach[track->count++] = reach;
    if (stature <= 0)
        stature = MGS_VR_STATURE_DEFAULT;
    need = stature * MGS_VR_FIST_PUSH / 1000;
    retract = stature * MGS_VR_FIST_RETRACT / 1000;
    if (track->spent)
    {
        if (track->since < MGS_VR_FIST_GAP)
            ++track->since;
        if (reach > track->furthest)
            track->furthest = reach;
        if (reach <= track->furthest - retract)
            track->pulled = 1;
        if (!track->pulled || track->since < MGS_VR_FIST_GAP)
            return 0;
        /* Pulled back: armed again. The push counts from the nearest point in the window, so
         * the retreat itself never strikes, and a jab already under way counts in full. */
        track->spent = 0;
        track->pulled = 0;
    }
    push = reach - track->reach[0];
    {
        int index;

        /* From the nearest point in the window: a jab out of a pull back counts in full. */
        for (index = 1; index < track->count; ++index)
            if (reach - track->reach[index] > push)
                push = reach - track->reach[index];
    }
    if (!touching || push < need)
        return 0;
    track->spent = 1;
    track->furthest = reach;
    track->since = 0;
    return 1;
}

int MgsVrFistStep(MgsVrFistTrack *hit, MgsVrFistTrack *swing, int reach, int touching, int stature)
{
    int result = 0;

    if (MgsVrFistStrike(swing, reach, 1, stature))
        result |= MGS_VR_FIST_SOUND;
    if (MgsVrFistStrike(hit, reach, touching, stature))
        result |= MGS_VR_FIST_HIT;
    return result;
}

int MgsVrHandTouches(const short position[3], int reach_xz, int reach_y)
{
    int points[MGS_VR_HANDS * 3];
    int count, index;

    count = MgsVrHandPoints(points);
    for (index = 0; index < count; ++index)
    {
        const int *point = &points[index * 3];

        if (abs(point[0] - position[0]) <= reach_xz && abs(point[2] - position[2]) <= reach_xz &&
            abs(point[1] - position[1]) <= reach_y)
            return 1;
    }
    return 0;
}

void MgsVrTakeRequests(int out[4])
{
    unsigned index;

    for (index = 0; index < 4; ++index)
    {
        out[index] = requests[index];
        requests[index] = MGS_VR_KEEP;
    }
}

int MgsVrPunchDamage(int damage)
{
    static int tenths;

    if (!enabled || damage <= 0)
        return damage;
    tenths += damage;
    damage += tenths / 10;
    tenths %= 10;
    return damage;
}

static int boss;

void MgsVrSetBoss(int alive)
{
    boss = alive != 0;
}

int MgsVrBoss(void)
{
    return enabled && boss;
}

int MgsVrTakeThrow(void)
{
    if (throw_frames <= 0)
        return 0;
    throw_frames = 0;
    return 1;
}

void MgsVrPunchPosition(int position[3])
{
    unsigned index;

    for (index = 0; index < 3; ++index)
        position[index] = (int)lrintf(pose.punch[index]);
}

void MgsVrSetTargets(const int *centres, int count)
{
    target_count = count < 0 ? 0 : count > MGS_VR_TARGETS ? MGS_VR_TARGETS : count;
    if (target_count)
        memcpy(targets, centres, (size_t)target_count * 3 * sizeof(int));
}

int MgsVrGetTargets(int centres[MGS_VR_TARGETS * 3])
{
    memcpy(centres, targets, sizeof(targets));
    return target_count;
}

unsigned MgsVrTakeEvents(void)
{
    unsigned taken = events;

    if (throw_frames > 0)
        --throw_frames;
    events = 0;
    return taken;
}

int MgsVrTakeBodyShift(int *dx, int *dz)
{
    float x, z, length;

    if (!enabled)
        return 0;
    x = shift_left[0];
    z = shift_left[1];
    length = sqrtf(x * x + z * z);
    if (length < 1.0f)
    {
        shift_left[0] = shift_left[1] = 0.0f;
        return 0;
    }
    if (length > VR_SHIFT_STEP)
    {
        x *= VR_SHIFT_STEP / length;
        z *= VR_SHIFT_STEP / length;
    }
    shift_left[0] -= x;
    shift_left[1] -= z;
    if (dx)
        *dx = (int)lrintf(x);
    if (dz)
        *dz = (int)lrintf(z);
    return 1;
}

/* Rounded away from zero, so that rounding never lets Snake creep into a body. */
static int RoundOut(float value)
{
    return (int)(value < 0.0f ? floorf(value) : ceilf(value));
}

/* Where a step from from to to ends beside one body. Returns whether the body changed it. */
static int BlockBeside(int to[2], const int from[2], const int body[2])
{
    float from_x = (float)(from[0] - body[0]), from_z = (float)(from[1] - body[1]);
    float to_x = (float)(to[0] - body[0]), to_z = (float)(to[1] - body[1]);
    float from_length = sqrtf(from_x * from_x + from_z * from_z);
    float to_length = sqrtf(to_x * to_x + to_z * to_z);
    float gap = from_length < MGS_VR_BODY_GAP ? from_length : MGS_VR_BODY_GAP;
    float step_x = to_x - from_x, step_z = to_z - from_z;
    float inward;

    if (to_length >= gap)
        return 0;
    /* Within 30 degrees of straight at him: stop at the contact instead of slipping around him. */
    inward = -(step_x * from_x + step_z * from_z);
    if (to_length < 1.0f || inward > 0.866f * from_length * sqrtf(step_x * step_x + step_z * step_z))
    {
        to_x = from_x;
        to_z = from_z;
        to_length = from_length;
    }
    to[0] = body[0] + RoundOut(to_x * gap / to_length);
    to[1] = body[1] + RoundOut(to_z * gap / to_length);
    return 1;
}

int MgsVrBlockStep(int step[2], const int from[2], const int (*bodies)[2], int count)
{
    int to[2] = {from[0] + step[0], from[1] + step[1]};
    int index, pass, cut, changed = 0;

    /* Sliding off one body can run into the next one: settled within a few rounds, or no step. */
    for (pass = 0; pass < 4; ++pass)
    {
        cut = 0;
        for (index = 0; index < count; ++index)
            cut |= BlockBeside(to, from, bodies[index]);
        changed |= cut;
        if (!cut)
            break;
    }
    if (!changed)
        return 0;
    step[0] = cut ? 0 : to[0] - from[0];
    step[1] = cut ? 0 : to[1] - from[1];
    return 1;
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

void MgsVrSetBody(int x, int floor, int z)
{
    body[0] = x;
    body[1] = floor;
    body[2] = z;
}

void MgsVrSetHeldInstance(unsigned identity)
{
    if (!held_instance)
        held_instance = identity;
}

unsigned MgsVrTakeHeldInstance(void)
{
    unsigned identity = held_instance;

    held_instance = 0;
    return identity;
}

void MgsVrGetBody(int out[3])
{
    memcpy(out, body, sizeof(body));
}

int MgsVrAimDirection(int *yaw)
{
    if (!MgsVrGetPose(NULL) || !(pose.flags & MGS_VR_AIM_VALID))
        return 0;
    if (pose.aim[0] * pose.aim[0] + pose.aim[2] * pose.aim[2] < 1e-6f)
        return 0;
    if (yaw)
        *yaw = Angle(pose.aim[0], pose.aim[2]);
    return 1;
}

int MgsVrFaceDirection(int *yaw)
{
    if (!MgsVrGetPose(NULL) || !(pose.flags & MGS_VR_FACE_VALID))
        return 0;
    if (!Finite(pose.face[0]) || !Finite(pose.face[1]) || pose.face[0] * pose.face[0] + pose.face[1] * pose.face[1] < 1e-6f)
        return 0;
    if (yaw)
        *yaw = Angle(pose.face[0], pose.face[1]);
    return 1;
}

int MgsVrAimRay(float direction[3], int position[3])
{
    unsigned index;

    if (aim_second)
        return MgsVrSecondAimRay(direction, position);
    if (!(view_flags & MGS_VR_VIEW_GAMEPLAY) || !MgsVrGetPose(NULL) || !(pose.flags & MGS_VR_AIM_VALID))
        return 0;
    for (index = 0; index < 3; ++index)
    {
        if (direction)
            direction[index] = pose.aim[index];
        if (position)
            position[index] = (int)lrintf(pose.hand[index]);
    }
    return 1;
}

unsigned MgsVrWornMask(void)
{
    if (!MgsVrGetPose(NULL))
        return 0;
    return pose.worn & ((1u << 24) - 1u);
}

int MgsVrSecondWeapon(void)
{
    if (!(view_flags & MGS_VR_VIEW_GAMEPLAY) || !MgsVrGetPose(NULL))
        return -1;
    return pose.second_weapon;
}

int MgsVrTakeSecondShots(void)
{
    int shots = second_pending;

    second_pending = 0;
    return MgsVrSecondWeapon() < 0 ? 0 : shots;
}

int MgsVrSecondAimRay(float direction[3], int position[3])
{
    unsigned index;

    if (MgsVrSecondWeapon() < 0)
        return 0;
    for (index = 0; index < 3; ++index)
    {
        if (direction)
            direction[index] = pose.second_aim[index];
        if (position)
            position[index] = (int)lrintf(Clamp(pose.second_hand[index], -32000.0f, 32000.0f));
    }
    return 1;
}

void MgsVrAimSecond(int on)
{
    aim_second = on != 0;
}

int MgsVrLensEnabled(void)
{
    return MgsVrLensOption() && !scripted_scene;
}

int MgsVrLensOption(void)
{
    return enabled && lens;
}

void MgsVrSetScripted(int scripted)
{
    scripted_scene = scripted != 0;
}

int MgsVrScoped(void)
{
    return MgsVrLensEnabled() && (pose.flags & MGS_VR_SCOPED) && MgsVrAimRay(NULL, NULL);
}

int MgsVrLensRay(float direction[3], int position[3], int *zoom)
{
    float length;
    unsigned index;

    if (!MgsVrLensEnabled() || !MgsVrGetPose(NULL) || !(pose.flags & MGS_VR_LENS_RAY) || (pose.flags & MGS_VR_LOB_VALID))
        return 0;
    length = sqrtf(pose.lob_step[0] * pose.lob_step[0] + pose.lob_step[1] * pose.lob_step[1] +
                   pose.lob_step[2] * pose.lob_step[2]);
    if (length < 1.0f)
        return 0;
    for (index = 0; index < 3; ++index)
    {
        if (direction)
            direction[index] = pose.lob_step[index] / length;
        if (position)
            position[index] = (int)lrintf(Clamp(pose.lob_from[index], -32000.0f, 32000.0f));
    }
    if (zoom)
        *zoom = (int)lrintf(Clamp(length, 320.0f, 3200.0f));
    return 1;
}

void MgsVrSetMissile(const int position[3], const int forward[3])
{
    missile_alive = position && forward;
    if (!missile_alive)
        return;
    memcpy(missile_position, position, sizeof(missile_position));
    memcpy(missile_forward, forward, sizeof(missile_forward));
}

int MgsVrGetMissile(int position[3], int forward[3])
{
    memcpy(position, missile_position, sizeof(missile_position));
    memcpy(forward, missile_forward, sizeof(missile_forward));
    return missile_alive;
}

void MgsVrEffect(int kind, const short position[3], const short back[3])
{
    unsigned index;
    MgsVrFx *fx;

    /* Only the headset's gameplay view draws them; cutscenes show the flat picture. */
    if (!enabled || !position || !(view_flags & MGS_VR_VIEW_GAMEPLAY) ||
        effect_count == (int)(sizeof(effects) / sizeof(effects[0])))
        return;
    fx = &effects[effect_count++];
    fx->kind = kind;
    for (index = 0; index < 3; ++index)
    {
        fx->position[index] = position[index];
        fx->back[index] = back ? back[index] : 0;
    }
}

int MgsVrTakeEffects(MgsVrFx out[MGS_VR_EFFECTS])
{
    int count = effect_count < MGS_VR_EFFECTS ? effect_count : MGS_VR_EFFECTS;

    memcpy(out, effects, (size_t)count * sizeof(out[0]));
    effect_count -= count;
    memmove(effects, effects + count, (size_t)effect_count * sizeof(effects[0]));
    return count;
}

int MgsVrTakeShutter(void)
{
    int pressed = shutter_frames > 0;

    shutter_frames = 0;
    return pressed;
}

int MgsVrTakeUse(void)
{
    int pressed = enabled && use_pending;

    use_pending = 0;
    return pressed;
}

int MgsVrWallHeld(void)
{
    return enabled && (pose.flags & MGS_VR_WALL_HOLD) != 0;
}

int MgsVrWallAllowed(void)
{
    return !enabled || MgsVrWallHeld();
}

static int launcher_loaded;

void MgsVrSetLauncherLoaded(int loaded)
{
    launcher_loaded = loaded ? 1 : 0;
}

int MgsVrLauncherBlocked(void)
{
    return enabled && !launcher_loaded;
}

void MgsVrSetPadSlot(int slot)
{
    pad_slot = slot ? 1 : 0;
}

int MgsVrPadSlot(void)
{
    return pad_slot;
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

/* Whole-screen tint noted by okajima/stgfd_io.c (stun flash). */
static int tint_time = -1000;
static unsigned tint_value;

void MgsVrNoteTint(int r, int g, int b, int mode, int time)
{
    if (!enabled)
        return;
    r = r < 0 ? 0 : r > 255 ? 255 : r;
    g = g < 0 ? 0 : g > 255 ? 255 : g;
    b = b < 0 ? 0 : b > 255 ? 255 : b;
    tint_value = (unsigned)r | ((unsigned)g << 8) | ((unsigned)b << 16) | ((unsigned)(mode & 255) << 24);
    tint_time = time;
}

int MgsVrGetTint(unsigned *rgb_mode, int time)
{
    if (time - tint_time > 1 || time < tint_time)
        return 0;
    *rgb_mode = tint_value;
    return 1;
}

/* Gas over the view noted by takabe/gas_efct.c. */
static int gas_time = -1000;
static unsigned gas_middle, gas_rim;

void MgsVrNoteGas(unsigned middle, unsigned rim, int time)
{
    if (!enabled)
        return;
    gas_middle = (middle & 0xffffffu) | 1u << 24;
    gas_rim = rim & 0xffffffu;
    gas_time = time;
}

int MgsVrGetGas(unsigned gas[2], int time)
{
    if (time - gas_time > 1 || time < gas_time)
        return 0;
    gas[0] = gas_middle;
    gas[1] = gas_rim;
    return 1;
}

static unsigned fog_value;

void MgsVrSetFog(int start, int width)
{
    start = start < 0 ? 0 : start > 255 ? 255 : start;
    width = width < 0 ? 0 : width > 255 ? 255 : width;
    fog_value = width > 0 ? (unsigned)start | ((unsigned)width << 8) | (1u << 16) : 0u;
}

unsigned MgsVrGetFog(void)
{
    return fog_value;
}

/* Wall textures rotated in VRAM by takabe/tex_scrl.c (VR only; see mgs_vr.h). */
static struct
{
    const void *owner;
    int id, rows, offset;
} tex_scroll[MGS_VR_TEX_SCROLLS];

void MgsVrTexScrollAdd(const void *owner, int id, int rows)
{
    int i;

    if (!MgsVrEnabled() || owner == NULL || rows <= 0 || rows > 255)
        return;
    for (i = 0; i < MGS_VR_TEX_SCROLLS; i++)
    {
        if (tex_scroll[i].owner == NULL)
        {
            tex_scroll[i].owner = owner;
            tex_scroll[i].id = id & 0xffff;
            tex_scroll[i].rows = rows;
            tex_scroll[i].offset = 0;
            return;
        }
    }
}

void MgsVrTexScrollMove(const void *owner, int speed, int template_rows)
{
    int i, step;

    for (i = 0; i < MGS_VR_TEX_SCROLLS; i++)
    {
        if (owner == NULL || tex_scroll[i].owner != owner)
            continue;
        /* The same rows as TexScrollMoveRects: row r now shows what row r + step showed. */
        step = speed < 0 ? speed + tex_scroll[i].rows : speed;
        if (step > template_rows)
            step = template_rows;
        if (step < 0)
            step = 0;
        tex_scroll[i].offset = (tex_scroll[i].offset + step) % tex_scroll[i].rows;
    }
}

void MgsVrTexScrollRemove(const void *owner)
{
    int i;

    for (i = 0; i < MGS_VR_TEX_SCROLLS; i++)
        if (owner != NULL && tex_scroll[i].owner == owner)
            memset(&tex_scroll[i], 0, sizeof(tex_scroll[i]));
}

void MgsVrGetTexScroll(unsigned out[MGS_VR_TEX_SCROLLS])
{
    int i;

    for (i = 0; i < MGS_VR_TEX_SCROLLS; i++)
        out[i] = tex_scroll[i].owner == NULL ? 0u
                 : (unsigned)tex_scroll[i].id | ((unsigned)tex_scroll[i].offset << 16) |
                       ((unsigned)tex_scroll[i].rows << 24);
}

/* Object labels noted by game/item.c; an entry not noted in the last tick is gone. */
#define VR_LABEL_SLOTS 16
static struct { const void *key; MgsVrLabel label; int time; } labels[VR_LABEL_SLOTS];

void MgsVrNoteLabel(const void *key, const short position[3], const char *text, int r, int g, int b, int style, int time)
{
    int index, slot = -1;

    if (!enabled || !key || !position || !text)
        return;
    for (index = 0; index < VR_LABEL_SLOTS; ++index)
    {
        if (labels[index].key == key && labels[index].label.style == (unsigned)style)
        {
            slot = index;
            break;
        }
        if (slot < 0 && (!labels[index].key || time - labels[index].time > 1 || time < labels[index].time))
            slot = index;
    }
    if (slot < 0)
        return;
    labels[slot].key = key;
    labels[slot].time = time;
    for (index = 0; index < 3; ++index)
        labels[slot].label.position[index] = position[index];
    labels[slot].label.color = (unsigned)(r & 255) | ((unsigned)(g & 255) << 8) | ((unsigned)(b & 255) << 16);
    labels[slot].label.style = (unsigned)style;
    memset(labels[slot].label.text, 0, sizeof(labels[slot].label.text));
    strncpy(labels[slot].label.text, text, sizeof(labels[slot].label.text) - 1);
}

int MgsVrGetLabels(MgsVrLabel out[MGS_VR_LABELS], int time)
{
    int count = 0, index;

    for (index = 0; index < VR_LABEL_SLOTS && count < MGS_VR_LABELS; ++index)
    {
        if (!labels[index].key || time - labels[index].time > 1 || time < labels[index].time)
            continue;
        out[count++] = labels[index].label;
    }
    return count;
}

/* Mines noted by bullet/jirai.c; an entry not noted for a few ticks is gone. */
#define VR_MINE_SLOTS 32
#define VR_MINE_STALE 3
static struct { const void *key; int position[3]; int time; } mines[VR_MINE_SLOTS];

void MgsVrNoteMine(const void *key, const short position[3], int time)
{
    int index, slot = -1;

    if (!enabled || !key || !position)
        return;
    for (index = 0; index < VR_MINE_SLOTS; ++index)
    {
        if (mines[index].key == key)
        {
            slot = index;
            break;
        }
        if (slot < 0 && (!mines[index].key || time - mines[index].time > VR_MINE_STALE || time < mines[index].time))
            slot = index;
    }
    if (slot < 0)
        return;
    mines[slot].key = key;
    mines[slot].time = time;
    for (index = 0; index < 3; ++index)
        mines[slot].position[index] = position[index];
}

int MgsVrGetMines(int positions[MGS_VR_MINES * 3], const int near[3], int time)
{
    long long best[MGS_VR_MINES];
    int count = 0, index, at, axis;

    for (index = 0; index < VR_MINE_SLOTS; ++index)
    {
        long long distance = 0;

        if (!mines[index].key || time - mines[index].time > VR_MINE_STALE || time < mines[index].time)
            continue;
        for (axis = 0; axis < 3; ++axis)
        {
            long long d = (long long)mines[index].position[axis] - (near ? near[axis] : 0);
            distance += d * d;
        }
        /* Insertion into the nearest-first list. */
        for (at = count; at > 0 && best[at - 1] > distance; --at)
        {
            if (at < MGS_VR_MINES)
            {
                best[at] = best[at - 1];
                memcpy(&positions[at * 3], &positions[(at - 1) * 3], 3 * sizeof(int));
            }
        }
        if (at >= MGS_VR_MINES)
            continue;
        best[at] = distance;
        memcpy(&positions[at * 3], mines[index].position, 3 * sizeof(int));
        if (count < MGS_VR_MINES)
            ++count;
    }
    return count;
}

static int underwater_time = -1000;

void MgsVrNoteUnderwater(int time)
{
    underwater_time = time;
}

int MgsVrUnderwater(int time)
{
    return enabled && time >= underwater_time && time - underwater_time <= 2;
}

static int torture_time = -1000;
static int torture_eye[3];
static int torture_yaw;
static int torture_hud[4];

void MgsVrSetTorture(const int eye[3], int yaw, int time)
{
    memcpy(torture_eye, eye, sizeof(torture_eye));
    torture_yaw = yaw & 4095;
    torture_time = time;
}

int MgsVrTortureView(int eye[3], int *yaw, int time)
{
    if (!enabled || time < torture_time || time - torture_time > 1)
        return 0;
    if (eye)
        memcpy(eye, torture_eye, sizeof(torture_eye));
    if (yaw)
        *yaw = torture_yaw;
    return 1;
}

static int torture_scene_time = -1000;

void MgsVrNoteTortureScene(int time)
{
    torture_scene_time = time;
}

int MgsVrTortureScene(int time)
{
    return enabled && time >= torture_scene_time && time - torture_scene_time <= 2;
}

void MgsVrSetTortureHud(int life, int life_max, int time_now, int time_max)
{
    torture_hud[0] = life;
    torture_hud[1] = life_max;
    torture_hud[2] = time_now;
    torture_hud[3] = time_max;
}

void MgsVrGetTortureHud(int hud[4])
{
    memcpy(hud, torture_hud, sizeof(torture_hud));
}

int MgsVrTortureRecovery(int amount)
{
    /* Halves carry over between punches, so the bonus averages out to exactly 1.5 times. */
    static int halves;

    if (!enabled || amount <= 0)
        return amount;
    halves += amount * 3;
    amount = halves / 2;
    halves %= 2;
    return amount;
}
