#ifndef MGS_VR_RIDE_H
#define MGS_VR_RIDE_H

/*
 * VR: the player's seat on the escape jeep (s19a garage, s19b tunnel).
 *
 * The headset used to stand on Snake's gunner body. That body is no seat: it breathes with his
 * animation, swings round the gun with his aim, and the game kicks that aim at random when he is
 * hit (GV_RandS(512), up to 45 degrees) or the jeep bumps something (GV_RandS(256)). In first
 * person the aim is the view, so the player was thrown about (Alisson 2026-12-22: "the camera
 * on the jeep keeps jumping"). The seat is the same place, bolted to the jeep: his resting
 * position and eye height, turned only by the jeep (and by the scripts that place him facing
 * ahead or back). Snake's own body, aim and hit box are left alone.
 *
 * Plain integers: no game headers, so tests link it alone.
 */

/* The gun's pivot on the jeep and Snake's place from it, as both stages keep them
 * (s19a GarageGunOffset / GarageSnakeOffset, s19b s19b_dword_800C3A48 / 800C3A50). */
#define MGS_VR_RIDE_PIVOT_Y 1435
#define MGS_VR_RIDE_PIVOT_Z (-925)
#define MGS_VR_RIDE_SNAKE_X 180
#define MGS_VR_RIDE_SNAKE_Y (-932)
#define MGS_VR_RIDE_SNAKE_Z (-340)

/* Script placement of the gunner (`turn` below). */
#define MGS_VR_RIDE_KEEP (-1)
#define MGS_VR_RIDE_AHEAD 0
#define MGS_VR_RIDE_BACK 2048

/* Head heights the resting eye height is the median of. */
#define MGS_VR_RIDE_SAMPLES 31

/* A new gunner sits down (his actor is created). */
void MgsVrRideReset(void);

/*
 * One game frame of the gunner, before he moves: the jeep's world matrix (4096 = 1, with its
 * scale) and heading, the script's placement, and how far the world was moved past the jeep this
 * frame (the tunnel's road; 0 in the garage). `head_y` is his animated head's height as last
 * drawn; it counts only while he is `idle`, until enough samples are in.
 */
void MgsVrRideUpdate(int tick, short matrix[3][3], const int position[3], int heading, int turn,
                     int idle, int head_y, const int scroll[3]);

/* The seat this frame (or the one before): eye position, facing (0..4095) and scroll. 0 = none. */
int MgsVrRideSeat(int tick, int eye[3], int *facing, int scroll[3]);

#endif
