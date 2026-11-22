#ifndef MGS_VR_H
#define MGS_VR_H

/*
 * VR head tracking and smooth locomotion.
 *
 * The Godot renderer owns the OpenXR session. Once per native frame it
 * returns the headset's forward direction, the movement reference direction
 * (head or left controller) and the left thumbstick, all already converted
 * to native world axes. The native side only:
 *   - points the first-person gameplay view along the head direction, so the
 *     flat window mirrors the headset and audio/scripts see a sensible camera;
 *   - turns the pad origin to the movement reference, so stick-forward walks
 *     where the player looks (or points);
 *   - feeds the thumbstick into pad 0 as an analog stick, so Snake keeps his
 *     original sneak/walk/run thresholds and collision.
 * Snake's position, collision and animation remain fully native.
 */

enum {
    MGS_VR_POSE_VALID = 1u,     /* a headset pose is available this frame */
    MGS_VR_STICK_ACTIVE = 2u    /* the VR thumbstick is outside its dead zone */
};

enum {
    MGS_VR_VIEW_GAMEPLAY = 1u   /* the first-person gameplay view is driving the camera */
};

typedef struct {
    unsigned flags;
    float forward[3];   /* head forward, native world axes, unit length */
    float move[2];      /* movement reference forward (x, z), native world axes */
    float stick[2];     /* left thumbstick, x right, y forward, -1..1 */
} MgsVrPose;

void MgsVrConfigure(int enabled);
int MgsVrEnabled(void);

/* Renderer side: latest pose received from the headset. */
void MgsVrSetPose(const MgsVrPose *pose);
int MgsVrGetPose(MgsVrPose *pose);

/* Camera side: whether VR drives the gameplay view, plus the native eye and facing. */
void MgsVrSetView(unsigned flags, const int eye[3], const int facing[2]);
void MgsVrGetView(unsigned *flags, int eye[3], int facing[2]);

/* Head direction in native angle units (0..4095); 0 when no pose is available. */
int MgsVrHeadDirection(int *yaw, int *pitch);
/* Movement reference yaw in native angle units; 0 when no pose is available. */
int MgsVrMoveDirection(int *yaw);
/* Analog stick bytes (PlayStation convention, 128 = centre, 0 = up/left). */
int MgsVrStickBytes(unsigned char *lx, unsigned char *ly);

#endif
