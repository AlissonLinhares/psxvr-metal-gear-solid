/* Modern VR Experience, "Increase soldiers' and cameras' vision and attack range"
 * (MGS_MODERN_ENEMY_RANGE): the distance the sight, firing and bullet-reach tests use. */
#include "mgs_enemy_range.h"
#include "mgs_vr_experience.h"

#include <assert.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>

/* The soldiers' sight test (enemy/enemy.c s00a_command_800C9E68 and the zako11a/e/f copies)
 * reduced to its distance part: 0 not seen, 1 seen far (the "?"), 2 seen. */
static int Sight(int eye_length, int vision_length, int dis)
{
    if (MgsEnemyRange(eye_length + 2000) < dis)
        return 0;
    return MgsEnemyRange(vision_length) < dis ? 1 : 2;
}

static void Original(void)
{
    MgsVrExperienceConfigure(0);
    assert(!MgsEnemyRangeEnabled());
    assert(MgsEnemyRange(6000) == 6000);
    assert(MgsEnemyRange(10000) == 10000);
    /* Every other Modern feature on, this one off: still the original ranges. */
    MgsVrExperienceConfigure(MGS_MODERN_ALL & ~MGS_MODERN_ENEMY_RANGE);
    assert(!MgsEnemyRangeEnabled());
    assert(MgsEnemyRange(4000) == 4000);
    assert(Sight(6000, 6000, 6001) == 1 && Sight(6000, 6000, 8001) == 0);
}

static void Modern(void)
{
    MgsVrExperienceConfigure(MGS_MODERN_ENEMY_RANGE);
    assert(MgsEnemyRangeEnabled());
    assert(MgsEnemyRange(6000) == 6000 * MGS_ENEMY_RANGE_SCALE);
    /* Soldier bullets (0x2710) reach the doubled firing range (COM_SHOOTRANGE = eye + 500). */
    assert(MgsEnemyRange(0x2710) >= MgsEnemyRange(6000 + 500));
    /* A guard with vision switched off (length 0, e.g. asleep or stunned) stays blind. */
    assert(MgsEnemyRange(0) == 0);
    assert(MgsEnemyRange(-1) == -1);
    /* Gun cameras without a range read 0xFFFF; a huge value must not overflow. */
    assert(MgsEnemyRange(0xFFFF) == 0x1FFFE);
    assert(MgsEnemyRange(INT_MAX) == INT_MAX);
    assert(MgsEnemyRange(INT_MAX / MGS_ENEMY_RANGE_SCALE + 1) == INT_MAX);
    /* Snake 9 m away from a guard with a 6 m eye: unseen in the original, seen now. */
    assert(Sight(6000, 6000, 9000) == 2);
    assert(Sight(6000, 6000, 12001) == 1);
    assert(Sight(6000, 6000, 16001) == 0);
    MgsVrExperienceConfigure(MGS_MODERN_ALL);
    assert(MgsEnemyRangeEnabled());
}

static void Environment(void)
{
    /* The launcher's variables: on only with MGS_VR_EXPERIENCE=modern and exactly "1". */
#ifdef _WIN32
    _putenv("MGS_VR_EXPERIENCE=modern");
    _putenv("MGS_MODERN_ENEMY_RANGE=1");
#else
    setenv("MGS_VR_EXPERIENCE", "modern", 1);
    setenv("MGS_MODERN_ENEMY_RANGE", "1", 1);
#endif
    MgsVrExperienceLoad();
    assert(MgsEnemyRange(4000) == 8000);
#ifdef _WIN32
    _putenv("MGS_MODERN_ENEMY_RANGE=0");
#else
    setenv("MGS_MODERN_ENEMY_RANGE", "0", 1);
#endif
    MgsVrExperienceLoad();
    assert(MgsEnemyRange(4000) == 4000);
#ifdef _WIN32
    _putenv("MGS_VR_EXPERIENCE=nostalgic");
    _putenv("MGS_MODERN_ENEMY_RANGE=1");
#else
    setenv("MGS_VR_EXPERIENCE", "nostalgic", 1);
    setenv("MGS_MODERN_ENEMY_RANGE", "1", 1);
#endif
    MgsVrExperienceLoad();
    assert(MgsEnemyRange(4000) == 4000);
}

int main(void)
{
    Original();
    Modern();
    Environment();
    puts("mgs_enemy_range_test: ok");
    return 0;
}
