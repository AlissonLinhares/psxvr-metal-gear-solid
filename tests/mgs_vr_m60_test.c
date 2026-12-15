/* VR M60 (include/mgs_vr_m60.h): only on the escape jeep, the gunner and its rounds. */
#include "mgs_vr_m60.h"

#include <assert.h>
#include <stdio.h>

/* mgs_bonus_items.c's developer option: it no longer gives the M60. */
static int all_weapons;
int MgsAllWeaponsEnabled(void) { return all_weapons; }

static int pending_shots;
static int takes;
static int TakeShots(void)
{
    int shots = pending_shots;

    pending_shots = 0;
    ++takes;
    return shots;
}

/* Regression (Alisson 2026-12-14: "with the M60 early you can shoot the barrels and skip the
 * scene"): no box, not "all weapons"; the M60 exists only while Snake mans the escape jeep. */
static void TestAvailable(void)
{
    MgsVrM60Reset();
    for (all_weapons = 0; all_weapons < 2; ++all_weapons)
        for (int tick = 0; tick < 5000; tick += 97)
            assert(!MgsVrM60Available(tick) && MgsVrM60ViewFlags(tick) == 0);
    all_weapons = 1;

    /* Manning the jeep: this frame and the next, not later (the gunner actor is gone). */
    MgsVrM60MarkGunner(500, 0);
    assert(MgsVrM60Gunner(500) && MgsVrM60Gunner(501) && !MgsVrM60Gunner(502) && !MgsVrM60Gunner(499));
    /* Regression (Alisson 2026-12-14: left behind when the jeep drove off): the renderer is told
     * Snake mans the jeep, so it rides with him (no room-scale jumps against the jeep's motion). */
    assert(MgsVrM60Available(500) && MgsVrM60ViewFlags(501) == (MGS_VR_VIEW_M60 | MGS_VR_VIEW_M60_GUNNER));
    assert(!(MgsVrM60ViewFlags(502) & MGS_VR_VIEW_M60_GUNNER));
    /* The jeep sequence over: gone again. */
    assert(!MgsVrM60Available(502) && MgsVrM60ViewFlags(600) == 0);
    /* Every frame marked: always on. */
    for (int tick = 1000; tick < 1100; ++tick)
    {
        MgsVrM60MarkGunner(tick, 0);
        assert(MgsVrM60Gunner(tick) && MgsVrM60Available(tick) && (MgsVrM60ViewFlags(tick) & MGS_VR_VIEW_M60_GUNNER));
        assert(!(MgsVrM60ViewFlags(tick) & MGS_VR_VIEW_M60_HALF));
    }
    MgsVrM60Reset();
    /* Never marked: tick 0 is not a gunner. */
    assert(!MgsVrM60Gunner(0) && !MgsVrM60Gunner(1));

    /* The flags stay clear of the view flags already used (mgs_vr.h: up to bit 13). */
    assert((MGS_VR_VIEW_M60 & 0x3fffu) == 0 && (MGS_VR_VIEW_M60_HALF & 0x3fffu) == 0 &&
           (MGS_VR_VIEW_M60_GUNNER & 0x3fffu) == 0);
    assert(MGS_VR_VIEW_M60 != MGS_VR_VIEW_M60_HALF && MGS_VR_VIEW_M60_GUNNER != MGS_VR_VIEW_M60 &&
           MGS_VR_VIEW_M60_GUNNER != MGS_VR_VIEW_M60_HALF);
}

/* Regression (Alisson 2026-12-14: "in the next area the world is small again, I feel like a
 * giant"): the tunnel (s19b) is built at half size. Its gunner says so, the garage's does not;
 * the flag goes with the gunner. */
static void TestHalfScale(void)
{
    MgsVrM60Reset();
    MgsVrM60MarkGunner(10, 0);
    assert(!(MgsVrM60ViewFlags(10) & MGS_VR_VIEW_M60_HALF));
    MgsVrM60MarkGunner(20, 1);
    assert(MgsVrM60ViewFlags(20) == (MGS_VR_VIEW_M60 | MGS_VR_VIEW_M60_GUNNER | MGS_VR_VIEW_M60_HALF));
    assert(MgsVrM60ViewFlags(21) & MGS_VR_VIEW_M60_HALF);
    assert(MgsVrM60ViewFlags(22) == 0); /* off the jeep: nothing */
    MgsVrM60Reset();
    assert(MgsVrM60ViewFlags(20) == 0);
}

static void TestShots(void)
{
    /* Only the M60 takes rounds; any other second weapon leaves them for vr_dual.c. */
    for (int weapon = -1; weapon <= 12; ++weapon)
    {
        pending_shots = 3;
        takes = 0;
        int shots = MgsVrM60Shots(weapon, TakeShots);
        if (weapon == MGS_VR_M60)
            assert(shots == 3 && pending_shots == 0 && takes == 1);
        else
            assert(shots == 0 && pending_shots == 3 && takes == 0);
    }
    /* Capped per frame; none, negative, no taker. */
    for (int sent = 0; sent < 40; ++sent)
    {
        pending_shots = sent;
        int shots = MgsVrM60Shots(MGS_VR_M60, TakeShots);
        assert(shots == (sent > MGS_VR_M60_SHOTS_MAX ? MGS_VR_M60_SHOTS_MAX : sent));
    }
    pending_shots = -4;
    assert(MgsVrM60Shots(MGS_VR_M60, TakeShots) == 0);
    assert(MgsVrM60Shots(MGS_VR_M60, NULL) == 0);
    /* A code above every native weapon slot (WP_Max = 10) and the FA-MAS request (64). */
    assert(MGS_VR_M60 >= 10 && MGS_VR_M60 < 64);
    assert(MGS_VR_M60_SE == 46);
}

/* Regression (Alisson 2026-12-14: "you see the tunnel pieces being created as you climb"):
 * VR draws six pieces each side of the jeep (2..13), the original four (4..11). */
static void TestRoad(void)
{
    int original = 0, vr = 0;

    for (int relative = 0; relative < 16; ++relative)
    {
        int shown = MgsVrM60RoadShown(relative, 0);
        assert(shown == ((unsigned)(relative - 4) < 8)); /* the original, unchanged */
        original += shown;
        vr += MgsVrM60RoadShown(relative, 1);
        if (shown)
            assert(MgsVrM60RoadShown(relative, 1)); /* never fewer than the original */
        assert(MgsVrM60RoadShown(relative, 1) == (relative >= 2 && relative <= 13));
    }
    assert(original == 8 && vr == 12);
    /* Six ahead of the jeep's piece (about 8) and six from it back. */
    int ahead = 0, behind = 0;
    for (int relative = 0; relative < 16; ++relative)
        if (MgsVrM60RoadShown(relative, 1))
            relative < 8 ? ++ahead : ++behind;
    assert(ahead == 6 && behind == 6);
}

/* Regression (Alisson 2026-12-15: "in the jeep the flame is almost the size of the screen"):
 * the native flash is drawn in native units; in the half-size tunnel one unit stands for twice
 * as much, so the flash is halved there: its real size (native size / the scene's scale) is the same on foot, in the garage and in the tunnel. */
static void TestFlashSize(void)
{
    struct { int marked, half; double scene; } places[] = {{0, 0, 1.0}, {1, 0, 1.0}, {1, 1, 0.5}};
    double real[3];

    for (int i = 0; i < 3; ++i)
    {
        MgsVrM60Reset();
        if (places[i].marked)
            MgsVrM60MarkGunner(100, places[i].half);
        real[i] = MgsVrM60FlashScale(100) / places[i].scene;
        assert(MgsVrM60SmokeAhead(100) / places[i].scene == 500.0);
    }
    assert(real[0] == MGS_VR_M60_FLASH_SCALE && real[1] == real[0] && real[2] == real[0]);
    /* The tunnel left behind: full size again. */
    MgsVrM60Reset();
    MgsVrM60MarkGunner(100, 1);
    assert(MgsVrM60FlashScale(105) == MGS_VR_M60_FLASH_SCALE && MgsVrM60SmokeAhead(105) == 500);
    MgsVrM60Reset();
}

int main(void)
{
    TestFlashSize();
    TestRoad();
    TestAvailable();
    TestHalfScale();
    TestShots();
    puts("mgs_vr_m60_test: PASS");
    return 0;
}
