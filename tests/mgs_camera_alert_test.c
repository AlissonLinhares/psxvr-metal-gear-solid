/* Modern VR: destroyed cameras raise a warning, not an alert (include/mgs_camera_alert.h). */
#include "mgs_camera_alert.h"
#include "mgs_vr_experience.h"

#include <assert.h>
#include <stdio.h>
#include <stdlib.h>

#ifdef _WIN32
#define SetVar(name, value) _putenv_s(name, value)
#define ClearVar(name) _putenv_s(name, "")
#else
#define SetVar(name, value) setenv(name, value, 1)
#define ClearVar(name) unsetenv(name)
#endif

/* The game's GM_SetNoise (game/g_macro.h): a quieter noise never replaces a louder one. */
static int noise_power, noise_length, noise_position;
static void SetNoise(int power, int length, int position)
{
    if (power < noise_power || (power == noise_power && length < noise_length))
        return;
    noise_power = power;
    noise_length = length;
    noise_position = position;
}

/* What camera.c / camera2.c do when the camera is destroyed at `position`. */
static void Destroy(int position)
{
    if (MgsCameraDestroyedWarning())
        SetNoise(MGS_CAMERA_WARNING_NOISE, MGS_CAMERA_WARNING_LENGTH, position);
}

static void Quiet(void) { noise_power = noise_length = noise_position = 0; }

/* A warning: the noise of an unsuppressed gunshot (guards say "?" and come to look), not the
 * explosion's 255 nor the alarm; footsteps/bullet impacts (100) and knocks (5) are quieter. */
static void TestWarningNoise(void)
{
    assert(MGS_CAMERA_WARNING_NOISE == 200 && MGS_CAMERA_WARNING_LENGTH == 2);
    assert(MGS_CAMERA_WARNING_NOISE < 255 && MGS_CAMERA_WARNING_NOISE > 100);
}

/* Every combination of the six Modern switches: the warning follows MGS_MODERN_CAMERA_ALERT
 * alone (the any-firearm switch, its neighbour, does not turn it on). */
static void TestSwitchCombinations(void)
{
    for (unsigned mask = 0; mask <= MGS_MODERN_ALL; ++mask)
    {
        MgsVrExperienceConfigure(mask);
        assert(MgsCameraDestroyedWarning() == ((mask & MGS_MODERN_CAMERA_ALERT) != 0));
    }
    MgsVrExperienceConfigure(MGS_MODERN_CAMERA_ANY_FIREARM);
    assert(!MgsCameraDestroyedWarning());
}

/* The noise is made at the camera; a grenade's louder blast in the same frame is kept. */
static void TestNoise(void)
{
    MgsVrExperienceConfigure(MGS_MODERN_CAMERA_ALERT);
    Quiet();
    Destroy(1234);
    assert(noise_power == 200 && noise_length == 2 && noise_position == 1234);

    Quiet();
    SetNoise(100, 2, 77); /* a bullet hitting the camera */
    Destroy(1234);
    assert(noise_power == 200 && noise_position == 1234);

    Quiet();
    SetNoise(255, 32, 99); /* the grenade that destroyed it */
    Destroy(1234);
    assert(noise_power == 255 && noise_length == 32 && noise_position == 99);

    MgsVrExperienceConfigure(0);
    Quiet();
    Destroy(1234);
    assert(noise_power == 0 && noise_position == 0);
}

/* As the launcher starts the game: Nostalgic (or no launcher) keeps the original quiet death. */
static void TestEnvironment(void)
{
    static const struct {
        const char *mode, *option;
        int warns;
    } cases[] = {
        {NULL, NULL, 0},          /* started without the launcher */
        {"nostalgic", "0", 0},    /* Nostalgic Experience */
        {"nostalgic", "1", 0},    /* a stale "1" does not leak into Nostalgic */
        {"modern", "0", 0},       /* Modern, option unticked */
        {"modern", NULL, 0},      /* Modern, variable missing */
        {"modern", "true", 0},    /* only exactly "1" is on */
        {"modern", "1", 1},       /* Modern, option ticked */
    };

    for (size_t i = 0; i < sizeof cases / sizeof cases[0]; ++i)
    {
        if (cases[i].mode) SetVar("MGS_VR_EXPERIENCE", cases[i].mode); else ClearVar("MGS_VR_EXPERIENCE");
        if (cases[i].option) SetVar("MGS_MODERN_CAMERA_ALERT", cases[i].option); else ClearVar("MGS_MODERN_CAMERA_ALERT");
        MgsVrExperienceLoad();
        assert(MgsCameraDestroyedWarning() == cases[i].warns);
    }
    ClearVar("MGS_VR_EXPERIENCE");
    ClearVar("MGS_MODERN_CAMERA_ALERT");
}

int main(void)
{
    TestWarningNoise();
    TestSwitchCombinations();
    TestNoise();
    TestEnvironment();
    puts("mgs_camera_alert_test: ok");
    return 0;
}
