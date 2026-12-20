/* Modern VR "No damage cooldown (enemies only)": decision helpers used by the soldier code. */
#include "mgs_modern_damage.h"
#include "mgs_vr_experience.h"

#include <assert.h>
#include <stdio.h>
#include <stdlib.h>

#define TARGET_AVAIL MGS_MODERN_TARGET_AVAIL
#define TARGET_CAPTURE 0x0002u
#define TARGET_POWER MGS_MODERN_TARGET_POWER
#define TARGET_PUSH 0x0008u
#define TARGET_SEEK 0x0010u
#define TARGET_C4 0x0040u
#define TARGET_TOUCH 0x0080u

static void TestBitsMatchTheGame(void)
{
    /* game/g_define.h: TARGET_AVAIL = 1, TARGET_POWER = 4. */
    assert(MGS_MODERN_TARGET_AVAIL == 1u);
    assert(MGS_MODERN_TARGET_POWER == 4u);
}

static void TestOffKeepsTheOriginalCooldown(void)
{
    MgsVrExperienceConfigure(0);
    assert(!MgsModernNoDamageCooldown());
    assert(MgsModernReactionClass(TARGET_AVAIL, 100) == TARGET_AVAIL);
    assert(MgsModernReactionClass(TARGET_AVAIL | TARGET_C4, 1) == (TARGET_AVAIL | TARGET_C4));
    assert(MgsModernDownedHit(TARGET_POWER, 50) == MGS_MODERN_DOWN_NONE);
    assert(MgsModernDownedHit(TARGET_POWER, 0) == MGS_MODERN_DOWN_NONE);
}

static void TestOtherModernFeaturesDoNotTurnItOn(void)
{
    MgsVrExperienceConfigure(MGS_MODERN_ALL & ~MGS_MODERN_NO_DAMAGE_COOLDOWN);
    assert(!MgsModernNoDamageCooldown());
    assert(MgsModernReactionClass(TARGET_AVAIL, 100) == TARGET_AVAIL);
    assert(MgsModernDownedHit(TARGET_POWER, 0) == MGS_MODERN_DOWN_NONE);
}

static void TestLivingEnemyStaysHittable(void)
{
    MgsVrExperienceConfigure(MGS_MODERN_NO_DAMAGE_COOLDOWN);
    assert(MgsModernNoDamageCooldown());
    /* CheckDamage resets the class to AVAIL: the next hit must still land. */
    assert(MgsModernReactionClass(TARGET_AVAIL, 100) == (TARGET_AVAIL | TARGET_POWER));
    assert(MgsModernReactionClass(TARGET_AVAIL, 1) == (TARGET_AVAIL | TARGET_POWER));
    /* Only POWER is added: no capture, push, touch or seek while thrown or lying. */
    unsigned kept = MgsModernReactionClass(TARGET_AVAIL | TARGET_C4, 64);
    assert(kept == (TARGET_AVAIL | TARGET_C4 | TARGET_POWER));
    assert(!(kept & (TARGET_CAPTURE | TARGET_PUSH | TARGET_TOUCH | TARGET_SEEK)));
    /* Idempotent when the state already set the full class. */
    unsigned full = TARGET_AVAIL | TARGET_CAPTURE | TARGET_POWER | TARGET_PUSH | TARGET_SEEK | TARGET_TOUCH;
    assert(MgsModernReactionClass(full, 64) == full);
}

static void TestDeadEnemyIsNotHittable(void)
{
    MgsVrExperienceConfigure(MGS_MODERN_NO_DAMAGE_COOLDOWN);
    assert(MgsModernReactionClass(TARGET_AVAIL, 0) == TARGET_AVAIL);
    assert(MgsModernReactionClass(TARGET_AVAIL, -12) == TARGET_AVAIL);
}

static void TestHitWhileDown(void)
{
    MgsVrExperienceConfigure(MGS_MODERN_NO_DAMAGE_COOLDOWN);
    assert(MgsModernDownedHit(0, 100) == MGS_MODERN_DOWN_NONE);
    /* Capture, push or touch contact is not a hit. */
    assert(MgsModernDownedHit(TARGET_CAPTURE | TARGET_PUSH | TARGET_TOUCH, 100) == MGS_MODERN_DOWN_NONE);
    assert(MgsModernDownedHit(TARGET_POWER, 100) == MGS_MODERN_DOWN_HIT);
    assert(MgsModernDownedHit(TARGET_POWER | TARGET_PUSH, 1) == MGS_MODERN_DOWN_HIT);
    assert(MgsModernDownedHit(TARGET_POWER, 0) == MGS_MODERN_DOWN_LETHAL);
    assert(MgsModernDownedHit(TARGET_POWER, -40) == MGS_MODERN_DOWN_LETHAL);
}

/* A soldier lying on the floor with 3 hits of health, shot 4 times in a row, as the soldier
 * code sees it: GM_PowerTarget lowers vital and sets damaged, the floor state reads the hit. */
static void TestEveryShotCounts(void)
{
    unsigned target_class;
    unsigned damaged = 0;
    int vital = 48;
    int hits = 0, lethal = 0, missed = 0;

    MgsVrExperienceConfigure(MGS_MODERN_NO_DAMAGE_COOLDOWN);
    for (int shot = 0; shot < 4; ++shot)
    {
        target_class = MgsModernReactionClass(TARGET_AVAIL, vital); /* frame start, floor state */
        if (target_class & TARGET_POWER)
        {
            vital -= 16;
            damaged |= TARGET_POWER;
        }
        else
            ++missed;
        switch (MgsModernDownedHit(damaged, vital))
        {
        case MGS_MODERN_DOWN_HIT: ++hits; break;
        case MGS_MODERN_DOWN_LETHAL: ++lethal; break;
        default: break;
        }
        damaged &= ~TARGET_POWER;
    }
    assert(hits == 2 && lethal == 1 && missed == 1 && vital == 0);

    /* The original game: the lying soldier takes none of them. */
    MgsVrExperienceConfigure(0);
    vital = 48;
    for (int shot = 0; shot < 4; ++shot)
        assert(!(MgsModernReactionClass(TARGET_AVAIL, vital) & TARGET_POWER));
}

static void TestLauncherEnvironment(void)
{
#ifdef _WIN32
#define SETENV(name, value) _putenv_s(name, value)
#else
#define SETENV(name, value) setenv(name, value, 1)
#endif
    SETENV("MGS_VR_EXPERIENCE", "modern");
    SETENV("MGS_MODERN_NO_DAMAGE_COOLDOWN", "1");
    MgsVrExperienceLoad();
    assert(MgsModernNoDamageCooldown());

    SETENV("MGS_MODERN_NO_DAMAGE_COOLDOWN", "0");
    MgsVrExperienceLoad();
    assert(!MgsModernNoDamageCooldown());

    SETENV("MGS_MODERN_NO_DAMAGE_COOLDOWN", "1");
    SETENV("MGS_VR_EXPERIENCE", "nostalgic");
    MgsVrExperienceLoad();
    assert(!MgsModernNoDamageCooldown());
    assert(MgsModernReactionClass(TARGET_AVAIL, 100) == TARGET_AVAIL);
}

int main(void)
{
    TestBitsMatchTheGame();
    TestOffKeepsTheOriginalCooldown();
    TestOtherModernFeaturesDoNotTurnItOn();
    TestLivingEnemyStaysHittable();
    TestDeadEnemyIsNotHittable();
    TestHitWhileDown();
    TestEveryShotCounts();
    TestLauncherEnvironment();
    puts("mgs_modern_damage_test passed");
    return 0;
}
