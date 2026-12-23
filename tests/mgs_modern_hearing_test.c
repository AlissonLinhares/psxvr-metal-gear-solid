/* Modern VR "soldiers more sensitive to noise" (include/mgs_modern_hearing.h). */
#include "mgs_modern_hearing.h"
#include "mgs_vr_experience.h"

#include <assert.h>
#include <stdio.h>
#include <stdlib.h>

/* Nostalgic Experience, or the box unticked: the original noise, nothing heard everywhere. */
static void TestOffKeepsOriginal(void)
{
    unsigned masks[] = {0u, MGS_MODERN_ALL & ~MGS_MODERN_HEARING};

    for (size_t i = 0; i < sizeof masks / sizeof masks[0]; ++i)
    {
        MgsVrExperienceConfigure(masks[i]);
        MgsHearingReset();
        assert(MgsHearingShot(200, 10, 20, 30, 100) == 200);
        assert(MgsHearingShot(100, 10, 20, 30, 100) == 100);
        assert(!MgsHearingLevelWide(200, 10, 20, 30, 100));
        assert(!MgsHearingLevelWide(200, 10, 20, 30, 101));
    }
}

/* On: an unsuppressed shot is a gunshot (power 200) every guard hears, at any distance. */
static void TestShotHeardEverywhere(void)
{
    MgsVrExperienceConfigure(MGS_MODERN_HEARING);
    MgsHearingReset();
    assert(MgsHearingShot(200, -4000, 0, 12000, 50) == MGS_HEARING_GUNSHOT_POWER);
    assert(MgsHearingLevelWide(200, -4000, 0, 12000, 50));
    /* The PSG1 (original power 100, the footstep noise) becomes a gunshot too. */
    MgsHearingReset();
    assert(MgsHearingShot(100, 1, 2, 3, 60) == 200);
    assert(MgsHearingLevelWide(200, 1, 2, 3, 61));
    /* The whole Modern mode on works the same. */
    MgsVrExperienceConfigure(MGS_MODERN_ALL);
    MgsHearingReset();
    assert(MgsHearingShot(200, 5, 5, 5, 70) == 200);
    assert(MgsHearingLevelWide(200, 5, 5, 5, 70));
}

/* Only that shot, while it lasts: other noises keep the original distance rules. */
static void TestOnlyThatShot(void)
{
    MgsVrExperienceConfigure(MGS_MODERN_HEARING);

    /* Nothing fired yet (a Stinger launch is also power 200). */
    MgsHearingReset();
    assert(!MgsHearingLevelWide(200, 0, 0, 0, 0));

    MgsHearingShot(200, 100, 0, 100, 1000);
    /* Footsteps, the suppressed SOCOM / MP5 SD, explosions: unchanged. */
    assert(!MgsHearingLevelWide(100, 100, 0, 100, 1000));
    assert(!MgsHearingLevelWide(5, 100, 0, 100, 1000));
    assert(!MgsHearingLevelWide(255, 100, 0, 100, 1000));
    assert(!MgsHearingLevelWide(0, 100, 0, 100, 1000));
    /* A power-200 noise somewhere else (Stinger, another sound source). */
    assert(!MgsHearingLevelWide(200, 101, 0, 100, 1000));
    assert(!MgsHearingLevelWide(200, 100, 1, 100, 1000));
    assert(!MgsHearingLevelWide(200, 100, 0, 99, 1000));
    /* The shot's noise lasts a couple of frames; a later noise at the same spot is not it. */
    for (int age = 0; age <= MGS_HEARING_SHOT_FRAMES; ++age)
        assert(MgsHearingLevelWide(200, 100, 0, 100, 1000 + age));
    assert(!MgsHearingLevelWide(200, 100, 0, 100, 1000 + MGS_HEARING_SHOT_FRAMES + 1));
    assert(!MgsHearingLevelWide(200, 100, 0, 100, 999));
    /* A new shot replaces the old one. */
    MgsHearingShot(200, -7, 0, -7, 2000);
    assert(MgsHearingLevelWide(200, -7, 0, -7, 2001));
    assert(!MgsHearingLevelWide(200, 100, 0, 100, 2001));
    /* The game clock wrapping still counts the age correctly. */
    MgsHearingShot(200, 1, 1, 1, 0x7fffffff);
    assert(MgsHearingLevelWide(200, 1, 1, 1, (int)(0x7fffffffu + 2u)));
    /* Reset forgets it. */
    MgsHearingReset();
    assert(!MgsHearingLevelWide(200, 1, 1, 1, (int)(0x7fffffffu + 2u)));
}

/* Turned off mid-session (tests reconfigure): a remembered shot no longer counts. */
static void TestTurnedOff(void)
{
    MgsVrExperienceConfigure(MGS_MODERN_HEARING);
    MgsHearingReset();
    MgsHearingShot(200, 3, 3, 3, 10);
    MgsVrExperienceConfigure(0);
    assert(!MgsHearingLevelWide(200, 3, 3, 3, 10));
}

/* The launcher's environment variables reach the feature (mgs_vr_experience.c). */
static void SetEnv(const char *name, const char *value)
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

static void TestEnvironment(void)
{
    SetEnv("MGS_VR_EXPERIENCE", "modern");
    SetEnv("MGS_MODERN_HEARING", "1");
    MgsVrExperienceLoad();
    MgsHearingReset();
    assert(MgsHearingShot(100, 0, 0, 0, 1) == 200 && MgsHearingLevelWide(200, 0, 0, 0, 1));

    SetEnv("MGS_MODERN_HEARING", "0");
    MgsVrExperienceLoad();
    MgsHearingReset();
    assert(MgsHearingShot(100, 0, 0, 0, 1) == 100 && !MgsHearingLevelWide(200, 0, 0, 0, 1));

    /* Nostalgic mode wins over a stray "1". */
    SetEnv("MGS_VR_EXPERIENCE", "nostalgic");
    SetEnv("MGS_MODERN_HEARING", "1");
    MgsVrExperienceLoad();
    MgsHearingReset();
    assert(MgsHearingShot(200, 0, 0, 0, 1) == 200 && !MgsHearingLevelWide(200, 0, 0, 0, 1));

    SetEnv("MGS_VR_EXPERIENCE", NULL);
    SetEnv("MGS_MODERN_HEARING", NULL);
    MgsVrExperienceLoad();
    assert(MgsHearingShot(100, 0, 0, 0, 1) == 100);
}

/* Shots from 20 m on are investigated ("?", Alisson 2026-12-20), nearer ones raise the alarm
 * (2026-12-23); explosions raise the alarm
 * as in the original (2026-12-23, enemy/think.c: mgs_modern_guard_think_test.c). */
#define FAR 0, 0, 20000

static void TestReaction(void)
{
    MgsVrExperienceConfigure(MGS_MODERN_HEARING);
    /* A marked unsuppressed shot from afar: investigate like a footstep. */
    assert(MgsHearingReactPower(200, 1, FAR) == MGS_HEARING_INVESTIGATE_POWER);
    /* Less than 20 m away, in any direction (stairs too): the alarm. */
    assert(MGS_HEARING_ALARM_DISTANCE == 20000);
    assert(MgsHearingReactPower(200, 1, 0, 0, 0) == 200);
    assert(MgsHearingReactPower(200, 1, 0, 0, 19999) == 200 && MgsHearingReactPower(200, 1, -19999, 0, 0) == 200);
    assert(MgsHearingReactPower(200, 1, 12000, 0, 15999) == 200 && MgsHearingReactPower(200, 1, 12000, 0, -16000) == 100);
    assert(MgsHearingReactPower(200, 1, 12000, 1, 16000) == 100);
    assert(MgsHearingReactPower(200, 1, 65535, 65535, 65535) == 100); /* no overflow */
    assert(MgsHearingReactPower(100, 1, 0, 0, 500) == 100 && MgsHearingReactPower(5, 1, 0, 0, 500) == 5);
    /* Explosions (grenade, C4, claymore, Stinger hit): the original alarm. */
    assert(MgsHearingReactPower(255, 0, FAR) == 255 && MgsHearingReactPower(255, 1, FAR) == 255);
    /* A power-200 noise that is not a marked shot (Stinger launch): original rush. */
    assert(MgsHearingReactPower(200, 0, FAR) == 200);
    /* Footsteps, suppressed shots, silence: unchanged. */
    assert(MgsHearingReactPower(100, 1, FAR) == 100);
    assert(MgsHearingReactPower(5, 1, FAR) == 5);
    assert(MgsHearingReactPower(0, 0, FAR) == 0);

    /* Option off (Nostalgic, or unticked): explosions keep the original rush. */
    MgsVrExperienceConfigure(MGS_MODERN_ALL & ~MGS_MODERN_HEARING);
    assert(MgsHearingReactPower(255, 0, FAR) == 255);
    MgsVrExperienceConfigure(0);
    assert(MgsHearingReactPower(255, 0, FAR) == 255 && MgsHearingReactPower(200, 0, FAR) == 200);
    /* End to end with the option off: a shot is never marked, so it keeps the original rush. */
    MgsHearingReset();
    MgsHearingShot(200, 1, 1, 1, 5);
    assert(MgsHearingReactPower(200, MgsHearingLevelWide(200, 1, 1, 1, 5), FAR) == 200);
    /* ... and on: marked, heard everywhere, investigated. */
    MgsVrExperienceConfigure(MGS_MODERN_HEARING);
    MgsHearingShot(200, 1, 1, 1, 5);
    assert(MgsHearingReactPower(200, MgsHearingLevelWide(200, 1, 1, 1, 5), FAR) == 100);
}

int main(void)
{
    TestOffKeepsOriginal();
    TestShotHeardEverywhere();
    TestOnlyThatShot();
    TestTurnedOff();
    TestEnvironment();
    TestReaction();
    puts("MGS_MODERN_HEARING tests passed");
    return 0;
}
