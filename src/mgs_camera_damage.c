#include "mgs_camera_damage.h"
#include "mgs_vr_experience.h"

#define CAMERA_HIT_BULLET 1 /* okajima/bullet.c */
#define CAMERA_HIT_BLAST 2  /* bullet/blast.c, okajima/claymore.c, bullet blasts */

int MgsCameraBulletWeapon(int player_bullet, int weapon)
{
    if (player_bullet && MgsModern(MGS_MODERN_CAMERA_ANY_FIREARM))
        return MGS_CAMERA_PLAYER_BULLET;
    return weapon;
}

int MgsCameraTakesHit(int a_mode, int weapon)
{
    if (a_mode == CAMERA_HIT_BLAST)
        return 1;
    return a_mode == CAMERA_HIT_BULLET && weapon == MGS_CAMERA_PLAYER_BULLET &&
           MgsModern(MGS_MODERN_CAMERA_ANY_FIREARM);
}
