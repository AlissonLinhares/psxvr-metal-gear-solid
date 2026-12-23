#include "mgs_vr_ride.h"

static struct
{
    int seated;        /* seat[] is known */
    int tick;
    int seat[3];       /* the seat, at the feet of the resting Snake */
    int heading;
    int turn;
    int scroll[3];
    int samples[MGS_VR_RIDE_SAMPLES]; /* head over seat, sorted */
    int sample_count;
} ride;

void MgsVrRideReset(void)
{
    ride.seated = 0;
    ride.turn = MGS_VR_RIDE_AHEAD;
    ride.sample_count = 0;
}

static void AddSample(int height)
{
    int at;

    /* A head not drawn yet (no matrix) is no height. */
    if (ride.sample_count == MGS_VR_RIDE_SAMPLES || height <= 0 || height > 2500)
        return;
    for (at = ride.sample_count++; at > 0 && ride.samples[at - 1] > height; --at)
        ride.samples[at] = ride.samples[at - 1];
    ride.samples[at] = height;
}

void MgsVrRideUpdate(int tick, short matrix[3][3], const int position[3], int heading, int turn,
                     int idle, int head_y, const int scroll[3])
{
    int axis, side, x, y, z;

    /* The head was drawn over the seat of the frame before. */
    if (ride.seated && idle)
        AddSample(head_y - ride.seat[1]);
    if (turn != MGS_VR_RIDE_KEEP)
        ride.turn = turn;
    side = ride.turn == MGS_VR_RIDE_BACK ? -1 : 1;
    x = side * MGS_VR_RIDE_SNAKE_X;
    y = MGS_VR_RIDE_PIVOT_Y + MGS_VR_RIDE_SNAKE_Y;
    z = MGS_VR_RIDE_PIVOT_Z + side * MGS_VR_RIDE_SNAKE_Z;
    for (axis = 0; axis < 3; ++axis)
    {
        ride.seat[axis] = position[axis] +
                          (matrix[axis][0] * x + matrix[axis][1] * y + matrix[axis][2] * z) / 4096;
        ride.scroll[axis] = scroll[axis];
    }
    ride.heading = heading;
    ride.tick = tick;
    ride.seated = 1;
}

int MgsVrRideSeat(int tick, int eye[3], int *facing, int scroll[3])
{
    int axis;

    if (!ride.seated || ride.sample_count == 0 || tick - ride.tick < 0 || tick - ride.tick > 1)
        return 0;
    for (axis = 0; axis < 3; ++axis)
    {
        eye[axis] = ride.seat[axis];
        scroll[axis] = ride.scroll[axis];
    }
    eye[1] += ride.samples[ride.sample_count / 2];
    *facing = (ride.heading + ride.turn) & 4095;
    return 1;
}
