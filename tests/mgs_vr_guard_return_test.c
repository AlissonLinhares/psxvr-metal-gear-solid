/* VR: where a dead guard comes back in an alert (include/mgs_vr_guard_return.h), on small zone
 * maps, with the game's own zone search (libhzd/navigate.c, route.c). */
#include "mgs_vr_guard_return.h"

#include "libdg/libdg.h"
#include "mgs_vr.h"

#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define COUNT(array) ((int)(sizeof(array) / sizeof((array)[0])))

void HZD_MakeRoute(HZD_DEF *hzd, u_char *routes);

static int vr = 1, has_pose = 1, head_yaw;
static SVECTOR player;

int MgsVrEnabled(void) { return vr; }

int MgsVrHeadDirection(int *yaw, int *pitch)
{
    (void)pitch;
    *yaw = head_yaw;
    return has_pose;
}

void *GV_Malloc(int size) { return malloc((size_t)size); }
void GV_Free(void *memory) { free(memory); }

static int Turn(int x, int z)
{
    int turn = ((int)(atan2((double)(x - player.vx), (double)(z - player.vz)) * 651.8986) - head_yaw) & 4095;
    return turn > 2048 ? 4096 - turn : turn;
}

/* The game's 4:3 screen, seen from Snake: about 31 degrees to each side. */
void DG_PointCheck(SVECTOR *point, int count)
{
    (void)count;
    point->pad = Turn(point->vx, point->vz) < 352;
}

static HZD_ZON zones[8];
static u_char routes[64];
static HZD_DEF def;
static HZD_HDL hzd;

/* A corridor: zone i is at at[i], linked to its neighbours, 100 of route per step. */
static void Corridor(const short (*at)[2], int count)
{
    memset(zones, 0, sizeof zones);
    memset(&def, 0, sizeof def);
    memset(&hzd, 0, sizeof hzd);
    for (int i = 0; i < count; ++i)
    {
        int links = 0;

        zones[i].x = at[i][0];
        zones[i].z = at[i][1];
        memset(zones[i].nears, HZD_NO_ZONE, sizeof zones[i].nears);
        for (int near = i - 1; near <= i + 1; near += 2)
        {
            if (near < 0 || near >= count)
                continue;
            zones[i].nears[links] = (u_char)near;
            zones[i].dists[links++] = 100;
        }
    }
    def.n_zones = (short)count;
    def.zones = zones;
    hzd.def = &def;
    hzd.route = routes;
    HZD_MakeRoute(&def, routes);
    player.vx = at[0][0];
    player.vz = at[0][1];
}

static int Original(int to) { return HZD_BoundOutZone(&hzd, 0, to, MGS_VR_RETURN_ROUTE); }
static int Return(int to) { return MgsVrGuardReturnZone(&hzd, 0, to, &player, Original(to)); }

static const short straight[][2] = {{0, 0}, {0, 1500}, {0, 3000}, {0, 4500}, {0, 6500}, {0, 9000}, {0, 12000}};

/* Behind the player: the original comes back two steps away, VR waits for MGS_VR_RETURN_NEAR. */
static void TestBehind(void)
{
    Corridor(straight, COUNT(straight));
    head_yaw = 2048;
    assert(Original(6) == 2);
    assert(Return(6) == 4);
}

/* At the side of the view: off the 4:3 screen, but in the headset. */
static void TestSide(void)
{
    static const short corner[][2] = {{0, 0}, {2000, 2000}, {5000, 5000}, {7000, 7000}, {9000, -9000}};

    Corridor(corner, COUNT(corner));
    head_yaw = 0; /* the first zones are 45 degrees to the side, the last one is behind */
    assert(Original(4) == 2);
    assert(Return(4) == 4);
}

/* Everything in view: the farthest zone (the stage's entry here). */
static void TestAllVisible(void)
{
    Corridor(straight, COUNT(straight));
    head_yaw = 0;
    assert(Return(6) == 6);
}

/* A small room: no zone is far enough, so the farthest hidden one, unless it is too close. */
static void TestSmallRoom(void)
{
    static const short room[][2] = {{0, 0}, {0, 1000}, {0, 3500}, {0, 5000}};
    static const short tiny[][2] = {{0, 0}, {0, 500}, {0, 1000}, {1500, 1500}};

    Corridor(room, COUNT(room));
    head_yaw = 2048;
    assert(Return(3) == 3);
    Corridor(tiny, COUNT(tiny));
    assert(Return(3) == 3);
}

/* Snake stands in the entry zone, or no way leads there: a valid zone, never a hang. */
static void TestNoWay(void)
{
    Corridor(straight, COUNT(straight));
    head_yaw = 2048;
    assert(Return(0) == 0);
    memset(zones[2].nears, HZD_NO_ZONE, sizeof zones[2].nears);
    zones[2].nears[0] = 1;
    memset(zones[3].nears, HZD_NO_ZONE, sizeof zones[3].nears);
    zones[3].nears[0] = 4;
    HZD_MakeRoute(&def, routes);
    assert(Original(6) >= 0 && Return(6) >= 0 && Return(6) <= 2);
}

/* No VR, no headset pose, or no usable zone: the original answer. */
static void TestOriginalKept(void)
{
    Corridor(straight, COUNT(straight));
    head_yaw = 2048;
    vr = 0;
    assert(Return(6) == Original(6));
    vr = 1;
    has_pose = 0;
    assert(Return(6) == Original(6));
    has_pose = 1;
    assert(MgsVrGuardReturnZone(&hzd, HZD_NO_ZONE, 6, &player, 5) == 5);
    assert(MgsVrGuardReturnZone(&hzd, 0, COUNT(straight), &player, 5) == 5);
    hzd.route = NULL;
    assert(MgsVrGuardReturnZone(&hzd, 0, 6, &player, 5) == 5);
}

int main(void)
{
    TestBehind();
    TestSide();
    TestAllVisible();
    TestSmallRoom();
    TestNoWay();
    TestOriginalKept();
    puts("mgs_vr_guard_return_test: ok");
    return 0;
}
