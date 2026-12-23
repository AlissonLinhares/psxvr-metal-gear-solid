/* Shared by mgs_modern_hearing_s10_test.c and mgs_modern_hearing_s19_test.c: the noises a stage
 * guard is tested with, through his own ears and his own first reaction. */
#include "mgs_vr_experience.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

int     GM_NoisePower, GM_NoiseLength, GM_PlayerMap = 1, GM_PlayerStatus, GV_Time;
SVECTOR GM_NoisePosition, GM_PlayerPosition;
CONTROL *GM_WhereList[96];
static MAP     map;
static HZD_HDL hzd;

/* The game's distance, along the axis the test uses. */
int GV_DiffVec3(SVECTOR *a, SVECTOR *b) { return a->vx > b->vx ? a->vx - b->vx : b->vx - a->vx; }
MAP *GM_GetMap(int id) { return &map; }

enum { DEAF, INVESTIGATES, RUSHES };

/* A noise `distance` away; shot: an unsuppressed firearm (the weapons call MgsHearingShot). */
static void Noise(unsigned options, int power, int shot, int distance)
{
    MgsVrExperienceConfigure(options);
    MgsHearingReset();
    GV_Time = 100;
    memset(&GM_NoisePosition, 0, sizeof(GM_NoisePosition));
    GM_NoisePosition.vx = distance;
    GM_NoisePower = shot ? MgsHearingShot(power, distance, 0, 0, GV_Time) : power;
    GM_NoiseLength = 2;
}

/* reaction(): puts a guard at the origin and tells what the noise in the air does to him. */
static void TestHearing(int (*reaction)(void))
{
    static const unsigned off[] = { 0, MGS_MODERN_ALL & ~MGS_MODERN_HEARING };
    static const unsigned on[] = { MGS_MODERN_HEARING, MGS_MODERN_ALL };

    for (int i = 0; i < 2; i++)
    {
        /* Off: the original ears and the original rush. */
        Noise(off[i], 200, 1, 7999);
        assert(reaction() == RUSHES);
        Noise(off[i], 200, 1, 8000);
        assert(reaction() == DEAF);
        Noise(off[i], 200, 1, 30000);
        assert(reaction() == DEAF);
        /* On: an unsuppressed shot less than 20 m away raises the alarm, a farther one is
         * investigated. The PSG1 (its original noise is a footstep's, 100) too. */
        for (int distance = 999; distance <= 31999; distance += 1000)
        {
            Noise(on[i], 200, 1, distance);
            assert(reaction() == (distance < 20000 ? RUSHES : INVESTIGATES));
            Noise(on[i], 100, 1, distance);
            assert(reaction() == (distance < 20000 ? RUSHES : INVESTIGATES));
        }
        Noise(on[i], 200, 1, 20000);
        assert(reaction() == INVESTIGATES);
        /* Another loud noise (a Stinger launch) keeps the original distance and rush. */
        Noise(on[i], 200, 0, 30000);
        assert(reaction() == DEAF);
        Noise(on[i], 200, 0, 7999);
        assert(reaction() == RUSHES);
        /* Suppressed shots stay quiet; explosions raise the alarm from anywhere, on or off. */
        Noise(on[i], 5, 0, 500);
        assert(reaction() == DEAF);
        Noise(on[i], 255, 0, 30000);
        assert(reaction() == RUSHES);
        Noise(off[i], 255, 0, 30000);
        assert(reaction() == RUSHES);
        /* A guard in another area of the map hears nothing. */
        Noise(on[i], 200, 1, 1000);
        GM_PlayerMap = 2;
        assert(reaction() == DEAF);
        GM_PlayerMap = 1;
    }
}
