#include "mgs_vr_headshot.h"

int MgsHeadshotLineHitsHead(const int from[3], const int dir[3], const int head[3], int radius)
{
    double to_head[3], along = 0.0, dir_len2 = 0.0, head_len2 = 0.0, r = radius;
    int    i;

    for (i = 0; i < 3; i++)
    {
        to_head[i] = (double)head[i] - from[i];
        along += to_head[i] * dir[i];
        dir_len2 += (double)dir[i] * dir[i];
        head_len2 += to_head[i] * to_head[i];
    }
    if (dir_len2 <= 0.0)
        return 0;
    /* Behind the shot start by more than the radius: not on this shot. */
    if (along < 0.0 && along * along > r * r * dir_len2)
        return 0;
    /* Squared distance from the head to the line: |v|^2 - (v.d)^2 / |d|^2. */
    return head_len2 - along * along / dir_len2 <= r * r;
}

int MgsHeadshotLethal(int enabled, int player_bullet, int enemy_head, int line_hits)
{
    return enabled && player_bullet && enemy_head && line_hits;
}
