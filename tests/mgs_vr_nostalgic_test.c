/* Nostalgic Experience = original gameplay.
 *
 * Drives every Modern VR helper the vendor code calls (headshot, no damage cooldown, enemy
 * range, hearing, destroyed-camera warning, cameras broken by any firearm) through the
 * launcher's real environment variables, and checks that each one hands back the original
 * value unchanged when:
 *   - no launcher variables exist (game started by hand),
 *   - MGS_VR_EXPERIENCE=nostalgic, even with every MGS_MODERN_* switch left at "1",
 *   - MGS_VR_EXPERIENCE=modern with all switches "0",
 *   - modern with ONLY that feature's box unticked and the five others on (no cross-talk).
 * A last pass turns everything on to prove the test can see a change at all. */
#include "mgs_camera_alert.h"
#include "mgs_camera_damage.h"
#include "mgs_enemy_range.h"
#include "mgs_modern_damage.h"
#include "mgs_modern_hearing.h"
#include "mgs_vr_experience.h"
#include "mgs_vr_headshot.h"

#include <assert.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>

static const char *names[] = {
    "MGS_MODERN_HEADSHOT", "MGS_MODERN_NO_DAMAGE_COOLDOWN", "MGS_MODERN_ENEMY_RANGE",
    "MGS_MODERN_HEARING", "MGS_MODERN_CAMERA_ALERT", "MGS_MODERN_CAMERA_ANY_FIREARM",
};
#define FEATURES 6

static void Set(const char *name, const char *value)
{
#ifdef _WIN32
    _putenv_s(name, value ? value : "");
#else
    if (value)
        setenv(name, value, 1);
    else
        unsetenv(name);
#endif
}

/* Launch environment: mode NULL = variable absent; mask = which switches are "1". */
static void Launch(const char *mode, unsigned on, int absent)
{
    Set("MGS_VR_EXPERIENCE", mode);
    for (int i = 0; i < FEATURES; ++i)
        Set(names[i], absent ? NULL : ((on >> i) & 1u) ? "1" : "0");
    MgsVrExperienceLoad();
    MgsHearingReset();
}

static const int distances[] = {INT_MIN, -10000, -1, 0, 1, 500, 2000, 6000, 8000, 10000, 0x2710,
                                30000, INT_MAX / 2, INT_MAX / 2 + 1, INT_MAX};
static const int vitals[] = {-100, -1, 0, 1, 64, 1024, INT_MAX};

/* Headshot: target.c kills only when MgsHeadshotLethal says so, with enabled = MgsModern(). */
static void HeadshotIsOriginal(void)
{
    int enabled = MgsModern(MGS_MODERN_HEADSHOT);

    assert(!enabled);
    for (int a = 0; a < 2; ++a)
        for (int b = 0; b < 2; ++b)
            for (int c = 0; c < 2; ++c)
                assert(!MgsHeadshotLethal(enabled, a, b, c));
}

static void DamageIsOriginal(void)
{
    assert(!MgsModernNoDamageCooldown());
    for (unsigned cls = 0; cls < 0x400u; ++cls)
        for (size_t v = 0; v < sizeof vitals / sizeof vitals[0]; ++v) {
            /* The soldier's class after a hit is exactly what the original assigned. */
            assert(MgsModernReactionClass(cls, vitals[v]) == cls);
            /* A hit while lying / getting up is ignored, as in the original. */
            assert(MgsModernDownedHit(cls, vitals[v]) == MGS_MODERN_DOWN_NONE);
        }
}

static void RangeIsOriginal(void)
{
    assert(!MgsEnemyRangeEnabled());
    for (size_t i = 0; i < sizeof distances / sizeof distances[0]; ++i)
    {
        assert(MgsEnemyRange(distances[i]) == distances[i]);
        assert(MgsSoldierRange(distances[i]) == distances[i]);
        assert(!MgsSoldierInRange(distances[i], 8000, 1));
    }
    for (int d = -50; d < 40000; d += 7)
        assert(MgsEnemyRange(d) == d);
}

static void HearingIsOriginal(void)
{
    static const int shots[] = {0, 5, 50, 100, 200, 255};
    int tick = 1000;

    for (size_t s = 0; s < sizeof shots / sizeof shots[0]; ++s) {
        /* The shot's noise power is the original one and nothing is latched... */
        assert(MgsHearingShot(shots[s], 10, 20, 30, tick) == shots[s]);
        /* ...so no guard hears it from across the level, not even this frame or the next. */
        for (int age = 0; age <= MGS_HEARING_SHOT_FRAMES + 1; ++age)
            for (int p = 0; p <= 300; ++p)
                assert(!MgsHearingLevelWide(p, 10, 20, 30, tick + age));
        tick += 10;
    }
    /* Every noise is reacted to with its own power (no "?" for shots and blasts). */
    for (int p = -1; p <= 300; ++p) {
        assert(MgsHearingReactPower(p, 0, 30000, 0, 0) == p);
        assert(MgsHearingReactPower(p, MgsHearingLevelWide(p, 10, 20, 30, tick), 30000, 0, 0) == p);
    }
}

static void CameraAlertIsOriginal(void)
{
    assert(!MgsCameraDestroyedWarning());
}

static void CameraDamageIsOriginal(void)
{
    static const int weapons[] = {-1, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 15, 0x7fff,
                                  MGS_CAMERA_PLAYER_BULLET};

    for (size_t w = 0; w < sizeof weapons / sizeof weapons[0]; ++w) {
        /* bullet.c leaves the power target's weapon alone, Snake's or anyone's. */
        assert(MgsCameraBulletWeapon(1, weapons[w]) == weapons[w]);
        assert(MgsCameraBulletWeapon(0, weapons[w]) == weapons[w]);
        /* Cameras break only on a blast (a_mode 2), the original `a_mode != 2` test. */
        for (int a_mode = -1; a_mode <= 6; ++a_mode)
            assert(MgsCameraTakesHit(a_mode, weapons[w]) == (a_mode == 2));
    }
}

static void (*const original[FEATURES])(void) = {
    HeadshotIsOriginal, DamageIsOriginal,      RangeIsOriginal,
    HearingIsOriginal,  CameraAlertIsOriginal, CameraDamageIsOriginal,
};

static void AllOriginal(void)
{
    assert(MgsModernFeatures() == 0);
    for (int i = 0; i < FEATURES; ++i)
        original[i]();
}

int main(void)
{
    /* Started without the launcher. */
    Launch(NULL, 0, 1);
    AllOriginal();

    /* Nostalgic Experience, also with stale Modern switches ticked in the settings. */
    Launch("nostalgic", 0, 0);
    AllOriginal();
    Launch("nostalgic", (1u << FEATURES) - 1, 0);
    AllOriginal();
    Launch("nostalgic", (1u << FEATURES) - 1, 1);
    AllOriginal();

    /* Any mode text other than exactly "modern" is Nostalgic. */
    static const char *not_modern[] = {"", "Modern", "MODERN", "modern ", "1", "nostalgia"};
    for (size_t i = 0; i < sizeof not_modern / sizeof not_modern[0]; ++i) {
        Launch(not_modern[i], (1u << FEATURES) - 1, 0);
        AllOriginal();
    }

    /* Modern with every box unticked. */
    Launch("modern", 0, 0);
    AllOriginal();

    /* Modern, one box unticked, the five others on: that feature alone stays original. */
    for (int i = 0; i < FEATURES; ++i) {
        Launch("modern", ((1u << FEATURES) - 1) & ~(1u << i), 0);
        assert(!MgsModern(1u << i));
        original[i]();
    }

    /* Control: with everything on, each helper does change something (else the checks above
     * would prove nothing). */
    Launch("modern", (1u << FEATURES) - 1, 0);
    assert(MgsHeadshotLethal(MgsModern(MGS_MODERN_HEADSHOT), 1, 1, 1));
    assert(MgsModernReactionClass(MGS_MODERN_TARGET_AVAIL, 10) != MGS_MODERN_TARGET_AVAIL);
    assert(MgsEnemyRange(8000) != 8000);
    assert(MgsSoldierRange(8000) != 8000 && MgsSoldierInRange(9000, 8000, 1));
    assert(MgsHearingShot(100, 1, 2, 3, 50) != 100);
    assert(MgsHearingLevelWide(MGS_HEARING_GUNSHOT_POWER, 1, 2, 3, 50));
    assert(MgsHearingReactPower(MGS_HEARING_GUNSHOT_POWER, 1, 30000, 0, 0) != MGS_HEARING_GUNSHOT_POWER);
    assert(MgsCameraDestroyedWarning());
    assert(MgsCameraTakesHit(1, MgsCameraBulletWeapon(1, 0)));

    puts("Nostalgic (and each unticked Modern option) gives the original game's values.");
    return 0;
}
