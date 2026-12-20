#ifndef MGS_CAMERA_ALERT_H
#define MGS_CAMERA_ALERT_H

/*
 * Modern VR Experience, launcher option for destroyed cameras (MGS_MODERN_CAMERA_ALERT, see
 * mgs_vr_experience.h). In the original game a surveillance camera that is blown up dies
 * quietly. With this option on it raises a warning, not an alert: when it is destroyed it makes
 * the noise of an unsuppressed gunshot at its own position, so the guards who hear it show "?"
 * and come to look at the camera (the same reaction as to a gunshot), without the alarm.
 *
 *   enemy/camera.c, enemy/camera2.c:
 *     if (MgsCameraDestroyedWarning())
 *         GM_SetNoise(MGS_CAMERA_WARNING_NOISE, MGS_CAMERA_WARNING_LENGTH, &camera position);
 *
 * A louder noise already made in the same frame (a grenade's blast, 255) is kept: GM_SetNoise
 * never lowers it. Gun cameras (okajima/guncame.c) are left as in the original.
 * Off (Nostalgic mode, or the option unticked) the cameras behave as in the original.
 */

/* GM_SetNoise power and length of an unsuppressed gunshot (weapon/socom.c, weapon/famas.c):
 * the guards investigate, they do not raise the alarm. */
#define MGS_CAMERA_WARNING_NOISE 200
#define MGS_CAMERA_WARNING_LENGTH 2

/* Called once, when the camera's destruction starts. 1 when it should raise the warning. */
int MgsCameraDestroyedWarning(void);

#endif
