/* Modern VR "Cameras can be destroyed with any firearm" (include/mgs_camera_damage.h). */
#include "mgs_camera_damage.h"
#include "mgs_vr_experience.h"
#include <assert.h>
#include <stdio.h>

enum { HIT_NONE = -1, HIT_BULLET = 1, HIT_BLAST = 2, HIT_PUNCH = 3, HIT_KICK = 4, HIT_GRAB = 5 };
enum { WP_NONE = -1, WP_SOCOM = 0, WP_C4 = 6, WP_STINGER = 7, WP_CLAYMORE = 8 };

/* A camera's power target after GM_PowerTarget copied the attacker's a_mode and weapon. */
static int camera_breaks(int a_mode, int player_bullet)
{
    return MgsCameraTakesHit(a_mode, MgsCameraBulletWeapon(player_bullet, WP_NONE));
}

static void original_rules(void)
{
    /* Blasts always break cameras; nothing else does, Snake's bullets included. */
    assert(camera_breaks(HIT_BLAST, 0) && camera_breaks(HIT_BLAST, 1));
    assert(MgsCameraTakesHit(HIT_BLAST, WP_C4) && MgsCameraTakesHit(HIT_BLAST, WP_STINGER) &&
           MgsCameraTakesHit(HIT_BLAST, WP_CLAYMORE));
    assert(!camera_breaks(HIT_BULLET, 1) && !camera_breaks(HIT_BULLET, 0));
    /* Off: the bullet's target keeps the original WP_None. */
    assert(MgsCameraBulletWeapon(1, WP_NONE) == WP_NONE);
    assert(MgsCameraBulletWeapon(0, WP_SOCOM) == WP_SOCOM);
    /* A stale tag does nothing while the option is off. */
    assert(!MgsCameraTakesHit(HIT_BULLET, MGS_CAMERA_PLAYER_BULLET));
    for (int a_mode = HIT_PUNCH; a_mode <= HIT_GRAB; ++a_mode)
        assert(!camera_breaks(a_mode, 1));
    assert(!camera_breaks(HIT_NONE, 1) && !camera_breaks(0, 1));
}

int main(void)
{
    MgsVrExperienceConfigure(0);
    original_rules();

    /* Every other Modern feature on, this one off: still the original rules. */
    MgsVrExperienceConfigure(~(unsigned)MGS_MODERN_CAMERA_ANY_FIREARM);
    original_rules();

    MgsVrExperienceConfigure(MGS_MODERN_CAMERA_ANY_FIREARM);
    /* Snake's bullets (SOCOM, FAMAS, PSG1, dual wield: okajima/bullet.c, PLAYER_SIDE) break them. */
    assert(MgsCameraBulletWeapon(1, WP_NONE) == MGS_CAMERA_PLAYER_BULLET);
    assert(camera_breaks(HIT_BULLET, 1));
    /* Blasts still do. */
    assert(camera_breaks(HIT_BLAST, 0) && MgsCameraTakesHit(HIT_BLAST, WP_C4));
    /* Other a_mode 1 hits do not: enemy bullets and the held-grenade warning target
     * (weapon/grenade.c, NO_SIDE, WP_None). */
    assert(MgsCameraBulletWeapon(0, WP_NONE) == WP_NONE);
    assert(!camera_breaks(HIT_BULLET, 0));
    assert(!MgsCameraTakesHit(HIT_BULLET, WP_SOCOM));
    /* Fists, kicks, grabs and other modes carrying the tag still do nothing. */
    for (int a_mode = HIT_PUNCH; a_mode <= HIT_GRAB; ++a_mode)
        assert(!MgsCameraTakesHit(a_mode, MGS_CAMERA_PLAYER_BULLET));
    assert(!MgsCameraTakesHit(HIT_NONE, MGS_CAMERA_PLAYER_BULLET));
    assert(!MgsCameraTakesHit(0, MGS_CAMERA_PLAYER_BULLET));
    /* The tag stays outside the game's weapon ids (WP_None..WP_Max). */
    assert(MGS_CAMERA_PLAYER_BULLET > 0xff);

    /* Turning the option off again restores the original rules. */
    MgsVrExperienceConfigure(0);
    original_rules();
    puts("Cameras break on blasts, and on Snake's bullets only with Modern VR any-firearm cameras.");
    return 0;
}
