#include "mgs_vr_headshot.h"

void MgsHeadshotBounds(const int lo[3], const int hi[3], int low[3], int high[3])
{
    int axis;

    for (axis = 0; axis < 3; axis++)
    {
        low[axis] = lo[axis] - (axis == 1 ? 0 : MGS_HEADSHOT_MARGIN);
        high[axis] = hi[axis] + MGS_HEADSHOT_MARGIN;
    }
}

void MgsHeadshotCorners(const short m[3][3], const int t[3], const int lo[3], const int hi[3], int out[24])
{
    int low[3], high[3], corner, axis, i;

    MgsHeadshotBounds(lo, hi, low, high);
    for (corner = 0; corner < 8; corner++)
        for (i = 0; i < 3; i++)
        {
            double at = t[i];

            for (axis = 0; axis < 3; axis++)
                at += m[i][axis] / 4096.0 * (corner >> axis & 1 ? high[axis] : low[axis]);
            out[corner * 3 + i] = (int)(at < 0.0 ? at - 0.5 : at + 0.5);
        }
}

int MgsHeadshotSegmentHitsBox(const int from[3], const int to[3], const short m[3][3], const int t[3],
                              const int lo[3], const int hi[3], double *at)
{
    double enter = 0.0, leave = 1.0;
    int    box_low[3], box_high[3], axis, i;

    MgsHeadshotBounds(lo, hi, box_low, box_high);
    for (axis = 0; axis < 3; axis++)
    {
        double start = 0.0, step = 0.0, len2 = 0.0, low, high, first, last;

        if (lo[axis] >= hi[axis])
            return 0;
        /* World to part: the column of this axis, whatever its scale. */
        for (i = 0; i < 3; i++)
        {
            double c = m[i][axis];

            start += c * ((double)from[i] - t[i]);
            step += c * ((double)to[i] - from[i]);
            len2 += c * c;
        }
        if (len2 <= 0.0)
            return 0;
        start *= 4096.0 / len2;
        step *= 4096.0 / len2;
        low = box_low[axis];
        high = box_high[axis];
        if (step > -1e-9 && step < 1e-9)
        {
            if (start < low || start > high)
                return 0;
            continue;
        }
        first = (low - start) / step;
        last = (high - start) / step;
        if (first > last)
        {
            double swap = first;

            first = last;
            last = swap;
        }
        if (first > enter)
            enter = first;
        if (last < leave)
            leave = last;
        if (enter > leave)
            return 0;
    }
    if (at)
        *at = enter;
    return 1;
}

int MgsHeadshotLethal(int enabled, int player_bullet, int enemy_head, int line_hits)
{
    return enabled && player_bullet && enemy_head && line_hits;
}

int MgsHeadshotSeenPicture(int sent, int waiting)
{
    int seen = sent - waiting - 1;

    return seen > 0 ? seen : 0;
}
