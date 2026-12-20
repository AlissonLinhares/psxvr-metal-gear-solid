#include "mgs_vr_experience.h"

#include <assert.h>
#include <stdio.h>
#include <stdlib.h>

static const char *names[] = {
    "MGS_MODERN_HEADSHOT", "MGS_MODERN_NO_DAMAGE_COOLDOWN", "MGS_MODERN_ENEMY_RANGE",
    "MGS_MODERN_HEARING", "MGS_MODERN_CAMERA_ALERT", "MGS_MODERN_CAMERA_ANY_FIREARM",
};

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

static void SetAll(const char *value)
{
    for (int i = 0; i < 6; ++i)
        Set(names[i], value);
}

int main(void)
{
    /* No launcher (variables absent): original gameplay, loaded lazily on the first query. */
    Set("MGS_VR_EXPERIENCE", NULL);
    SetAll(NULL);
    assert(!MgsModern(MGS_MODERN_HEADSHOT));
    assert(MgsModernFeatures() == 0);

    /* Modern with every feature on. */
    Set("MGS_VR_EXPERIENCE", "modern");
    SetAll("1");
    MgsVrExperienceLoad();
    assert(MgsModernFeatures() == MGS_MODERN_ALL);
    for (int i = 0; i < 6; ++i)
        assert(MgsModern(1u << i));
    assert(MgsModern(MGS_MODERN_ALL));

    /* Each variable maps to its own bit and only "1" turns it on. */
    for (int i = 0; i < 6; ++i) {
        SetAll("0");
        Set(names[i], "1");
        MgsVrExperienceLoad();
        assert(MgsModernFeatures() == (1u << i));
        assert(!MgsModern(MGS_MODERN_ALL));
    }
    const char *not_on[] = {"0", "", "true", "yes", "2", " 1", "1 "};
    for (size_t i = 0; i < sizeof not_on / sizeof not_on[0]; ++i) {
        SetAll(not_on[i]);
        MgsVrExperienceLoad();
        assert(MgsModernFeatures() == 0);
    }

    /* Nostalgic (or any other mode) ignores stray feature variables. */
    SetAll("1");
    const char *other[] = {"nostalgic", "", "Modern", "MODERN"};
    for (size_t i = 0; i < sizeof other / sizeof other[0]; ++i) {
        Set("MGS_VR_EXPERIENCE", other[i]);
        MgsVrExperienceLoad();
        assert(MgsModernFeatures() == 0);
    }
    Set("MGS_VR_EXPERIENCE", NULL);
    MgsVrExperienceLoad();
    assert(MgsModernFeatures() == 0);

    /* Configure replaces the environment, drops unknown bits, and an empty query is false. */
    MgsVrExperienceConfigure(MGS_MODERN_HEARING | MGS_MODERN_CAMERA_ALERT | 0x80000000u);
    assert(MgsModernFeatures() == (MGS_MODERN_HEARING | MGS_MODERN_CAMERA_ALERT));
    assert(MgsModern(MGS_MODERN_HEARING | MGS_MODERN_CAMERA_ALERT));
    assert(!MgsModern(MGS_MODERN_HEARING | MGS_MODERN_HEADSHOT));
    assert(!MgsModern(0));
    assert(!MgsModern(0x80000000u));
    MgsVrExperienceConfigure(0);
    assert(!MgsModern(MGS_MODERN_HEARING));

    puts("Modern VR features follow the launcher's environment and stay off in Nostalgic.");
    return 0;
}
