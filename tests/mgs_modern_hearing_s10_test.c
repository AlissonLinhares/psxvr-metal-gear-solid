/* Modern VR "Soldiers more sensitive to noise" for the s10a guards: their own ears
 * (zk10act.c) and first reaction (think.c). */
#include "mgs_native.h"
#include "../vendor/mgs/source/overlays/s10a/animal/zako10/zk10act.c"
#include "../vendor/mgs/source/overlays/s10a/animal/zako10/think.c"
#undef printf
#undef fprintf
#include "mgs_modern_hearing.h"
#include "mgs_modern_stage_hearing.h"

Z10Commander Z10_Command;
int          Z10_EyeLength = 4000, Z10_Activated, Z10_PlayerAddress, Z10_PlayerMap;
SVECTOR      Z10_PlayerPosition;
static Work  guard;

static int Reaction(void)
{
    memset(&guard, 0, sizeof(guard));
    map.index = 1;
    map.hzd = &hzd;
    guard.control.map = &map;
    GM_WhereList[0] = &guard.control;
    guard.modetime[7] = 1;
    CheckNoise(&guard);
    PatrolEvents(&guard);
    if (guard.think2 == 7 && guard.think3 == 12)
        return RUSHES;
    if (guard.think2 == 1 && guard.think3 == 5)
        return INVESTIGATES;
    assert(guard.think2 == 0 && guard.think3 == 0);
    return DEAF;
}

int main(void)
{
    TestHearing(Reaction);
    puts("mgs_modern_hearing_s10_test: ok");
    return 0;
}
