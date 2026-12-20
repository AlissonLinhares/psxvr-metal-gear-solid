#ifndef MGS_VR_EXPERIENCE_H
#define MGS_VR_EXPERIENCE_H

/* Launcher "VR" tab: Nostalgic Experience (original gameplay) or Modern VR Experience
 * (each feature below can be turned off). The launcher sets one environment variable per
 * feature, "1" or "0", already resolved for the chosen mode: in Nostalgic all are "0".
 * Godot reads the same variables with OS.get_environment(). */
#define MGS_MODERN_HEADSHOT (1u << 0)            /* MGS_MODERN_HEADSHOT */
#define MGS_MODERN_NO_DAMAGE_COOLDOWN (1u << 1)  /* MGS_MODERN_NO_DAMAGE_COOLDOWN */
#define MGS_MODERN_ENEMY_RANGE (1u << 2)         /* MGS_MODERN_ENEMY_RANGE */
#define MGS_MODERN_HEARING (1u << 3)             /* MGS_MODERN_HEARING */
#define MGS_MODERN_CAMERA_ALERT (1u << 4)        /* MGS_MODERN_CAMERA_ALERT */
#define MGS_MODERN_CAMERA_ANY_FIREARM (1u << 5)  /* MGS_MODERN_CAMERA_ANY_FIREARM */
#define MGS_MODERN_ALL (MGS_MODERN_HEADSHOT | MGS_MODERN_NO_DAMAGE_COOLDOWN | MGS_MODERN_ENEMY_RANGE | \
                        MGS_MODERN_HEARING | MGS_MODERN_CAMERA_ALERT | MGS_MODERN_CAMERA_ANY_FIREARM)

/* Nonzero when every feature in `features` is on. Reads the environment on the first call. */
int MgsModern(unsigned features);
/* The enabled features as a mask (MgsModern without the test). */
unsigned MgsModernFeatures(void);
/* Sets the features directly, replacing the environment (tests and tools). */
void MgsVrExperienceConfigure(unsigned features);
/* Reads the environment again; MGS_VR_EXPERIENCE other than "modern" turns everything off. */
void MgsVrExperienceLoad(void);

#endif
