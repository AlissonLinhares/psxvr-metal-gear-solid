#include "mgs_vr_experience.h"

#include <stdlib.h>
#include <string.h>

static const struct {
    unsigned feature;
    const char *variable;
} variables[] = {
    {MGS_MODERN_HEADSHOT, "MGS_MODERN_HEADSHOT"},
    {MGS_MODERN_NO_DAMAGE_COOLDOWN, "MGS_MODERN_NO_DAMAGE_COOLDOWN"},
    {MGS_MODERN_ENEMY_RANGE, "MGS_MODERN_ENEMY_RANGE"},
    {MGS_MODERN_HEARING, "MGS_MODERN_HEARING"},
    {MGS_MODERN_CAMERA_ALERT, "MGS_MODERN_CAMERA_ALERT"},
    {MGS_MODERN_CAMERA_ANY_FIREARM, "MGS_MODERN_CAMERA_ANY_FIREARM"},
};

static unsigned enabled;
static int loaded;

static int On(const char *name)
{
    const char *value = getenv(name);
    return value && strcmp(value, "1") == 0;
}

void MgsVrExperienceLoad(void)
{
    const char *mode = getenv("MGS_VR_EXPERIENCE");
    unsigned features = 0;

    if (mode && strcmp(mode, "modern") == 0)
        for (size_t i = 0; i < sizeof variables / sizeof variables[0]; ++i)
            if (On(variables[i].variable))
                features |= variables[i].feature;
    enabled = features;
    loaded = 1;
}

void MgsVrExperienceConfigure(unsigned features)
{
    enabled = features & MGS_MODERN_ALL;
    loaded = 1;
}

unsigned MgsModernFeatures(void)
{
    if (!loaded)
        MgsVrExperienceLoad();
    return enabled;
}

int MgsModern(unsigned features)
{
    features &= MGS_MODERN_ALL;
    return features != 0 && (MgsModernFeatures() & features) == features;
}
