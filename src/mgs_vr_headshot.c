#include "mgs_vr_headshot.h"

int MgsHeadshotSegmentHitsBox(const int from[3], const int to[3], const short m[3][3], const int t[3],
                              const int lo[3], const int hi[3], double *at)
{
    double enter = 0.0, leave = 1.0;
    int    axis, i;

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
        low = lo[axis] - (axis == 1 ? 0 : MGS_HEADSHOT_MARGIN);
        high = hi[axis] + MGS_HEADSHOT_MARGIN;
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
