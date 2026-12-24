#include "mgs_vr_guard_return.h"

#include "libdg/libdg.h"
#include "mgs_vr.h"

#include <math.h>

#define NO_ROUTE 255
#define ANGLE_UNITS 651.8986f /* 4096 / 2 pi */

/* Steps between two zones: the lookup of libhzd/navigate.c (triangular matrix). */
static int Route(const HZD_HDL *hzd, int a, int b)
{
    int low = a < b ? a : b;
    int high = a < b ? b : a;

    if (a == b)
        return 0;
    return hzd->route[(low * (2 * hzd->def->n_zones - low - 3)) / 2 + high - 1];
}

/* The neighbour of `zone` nearest to `to`, as HZD_BoundOutZone picks it; `zone` when there is none. */
static int NextZone(const HZD_HDL *hzd, int zone, int to, int *length)
{
    const HZD_ZON *z = &hzd->def->zones[zone];
    int next = zone, best = NO_ROUTE, step = 0;

    for (int i = 0; i < 6 && z->nears[i] != HZD_NO_ZONE; ++i)
    {
        int route = Route(hzd, z->nears[i], to);

        if (route < best)
        {
            best = route;
            next = z->nears[i];
            step = z->dists[i];
        }
    }
    *length += step;
    return next;
}

static int OutOfView(const HZD_ZON *zone, const SVECTOR *player, int head_yaw)
{
    SVECTOR pos = {0};
    int yaw, turn;

    /* The flat view (cinema screen) and the zones the original refused. */
    pos.vx = zone->x;
    pos.vy = zone->y;
    pos.vz = zone->z;
    DG_PointCheck(&pos, 1);
    if (pos.pad != 0)
        return 0;

    yaw = (int)(atan2f((float)(zone->x - player->vx), (float)(zone->z - player->vz)) * ANGLE_UNITS);
    turn = (yaw - head_yaw) & 4095;
    return turn > MGS_VR_RETURN_VIEW && turn < 4096 - MGS_VR_RETURN_VIEW;
}

static float Distance(const HZD_ZON *zone, const SVECTOR *player)
{
    float x = (float)(zone->x - player->vx);
    float y = (float)(zone->y - player->vy);
    float z = (float)(zone->z - player->vz);

    return sqrtf(x * x + y * y + z * z);
}

int MgsVrGuardReturnZone(HZD_HDL *hzd, int from, int to, const SVECTOR *player, int original)
{
    int zones = hzd->def->n_zones;
    int hidden = -1, farthest = -1, length = 0, head_yaw;
    float hidden_distance = 0.0f, farthest_distance = -1.0f;

    if (!MgsVrEnabled() || !MgsVrHeadDirection(&head_yaw, NULL))
        return original;
    if (!hzd->route || from < 0 || from >= zones || to < 0 || to >= zones)
        return original;

    /* A walk never visits a zone twice, so `zones` steps are enough. */
    for (int zone = from, step = 0; step < zones; ++step)
    {
        const HZD_ZON *z = &hzd->def->zones[zone];
        int next = zone == to ? zone : NextZone(hzd, zone, to, &length);

        /* The original counts the step out of the zone too; the last zone always counts. */
        if (length > MGS_VR_RETURN_ROUTE || next == zone)
        {
            float distance = Distance(z, player);

            if (distance > farthest_distance)
            {
                farthest = zone;
                farthest_distance = distance;
            }
            if (OutOfView(z, player, head_yaw))
            {
                if (distance >= MGS_VR_RETURN_NEAR)
                    return zone;
                if (distance > hidden_distance)
                {
                    hidden = zone;
                    hidden_distance = distance;
                }
            }
        }
        if (next == zone)
            break;
        zone = next;
    }
    if (hidden >= 0 && hidden_distance >= MGS_VR_RETURN_CLOSE)
        return hidden;
    return farthest >= 0 ? farthest : original;
}
