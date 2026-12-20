#ifndef MGS_CAMERA_DAMAGE_H
#define MGS_CAMERA_DAMAGE_H

/*
 * Modern VR Experience, "Cameras can be destroyed with any firearm"
 * (MGS_MODERN_CAMERA_ANY_FIREARM, include/mgs_vr_experience.h).
 *
 * The original security cameras (enemy/camera.c, enemy/camera2.c) and gun cameras
 * (okajima/guncame.c) break only on a blast hit (power target a_mode 2: grenade, C4, claymore,
 * Nikita, Stinger) and clear every other hit. With the option on, a bullet from Snake's guns
 * (okajima/bullet.c, a_mode 1: SOCOM, FAMAS, PSG1, VR dual-wield) breaks them too, through the
 * cameras' own destruction branch. Fists (a_mode 3/4), the held-grenade warning target
 * (weapon/grenade.c, NO_SIDE, a_mode 1) and enemy bullets (ENEMY_SIDE, never reach a camera)
 * still do nothing.
 *
 * Snake's bullets are told apart by their power target's weapon field: GM_SetPowerTarget leaves
 * it WP_None and GM_PowerTarget copies it into each target hit. Only the cameras read this tag;
 * other weapon checks compare against WP_C4, WP_Stinger, WP_Claymore or WP_Max, never this value.
 */
#define MGS_CAMERA_PLAYER_BULLET 0x4d42 /* 'MB', outside every WP_* id */

/* The weapon a bullet's power target carries: the tag for Snake's bullets while the option is
 * on, otherwise weapon unchanged. */
int MgsCameraBulletWeapon(int player_bullet, int weapon);
/* Whether a camera's power hit (its target's a_mode and weapon) destroys the camera. */
int MgsCameraTakesHit(int a_mode, int weapon);

#endif
