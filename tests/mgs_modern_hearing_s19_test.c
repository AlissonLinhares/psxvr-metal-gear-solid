/* Modern VR "Soldiers more sensitive to noise" for the s19a guards (the escape): their own ears
 * (sensing.c) and first reactions (navigation.c, think.c). */
#include "mgs_native.h"
#include "../vendor/mgs/source/overlays/s19a/guard/sensing.c"
#include "../vendor/mgs/source/overlays/s19a/guard/navigation.c"
#include "../vendor/mgs/source/overlays/s19a/guard/think.c"
#undef printf
#undef fprintf
#include "mgs_modern_hearing.h"
#include "mgs_modern_stage_hearing.h"

static S19Work guard;

static void Hear(void)
{
    memset(&guard, 0, sizeof(guard));
    map.index = 1;
    map.hzd = &hzd;
    guard.control.map = &map;
    GM_WhereList[0] = &guard.control;
    guard.modetime[7] = 1;
    s19a_800D1D94(&guard);
}

static int Outcome(void)
{
    if (guard.think2 == 7 && (guard.think3 == 11 || guard.think3 == 12))
        return RUSHES;
    if (guard.think2 == 1 && guard.think3 == 5)
        return INVESTIGATES;
    assert(guard.think2 == 0 && guard.think3 == 0);
    return DEAF;
}

/* On patrol. */
static int Patrolling(void)
{
    Hear();
    if (guard.modetime[6] & 1)
        s19a_800D3EB4(&guard);
    return Outcome();
}

/* Checking something odd: there every noise but an explosion made him cry out. */
static int Checking(void)
{
    Hear();
    s19a_800D5484(&guard);
    return Outcome();
}

int main(void)
{
    TestHearing(Patrolling);
    TestHearing(Checking);
    /* Already investigating a noise: a shot does not turn into the alarm. */
    Noise(MGS_MODERN_HEARING, 200, 1, 30000);
    Hear();
    s19a_800D5624(&guard);
    assert(Outcome() == DEAF);
    Noise(MGS_MODERN_HEARING, 200, 1, 19999); /* ... unless it is near */
    Hear();
    s19a_800D5624(&guard);
    assert(Outcome() == RUSHES);
    Noise(0, 200, 1, 1000);
    Hear();
    s19a_800D5624(&guard);
    assert(Outcome() == RUSHES);
    puts("mgs_modern_hearing_s19_test: ok");
    return 0;
}
