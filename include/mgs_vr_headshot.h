#ifndef MGS_VR_HEADSHOT_H
#define MGS_VR_HEADSHOT_H

/* Modern VR Experience, "Head shot (enemies only)": one player bullet through a guard's head
 * kills him. The head is the box of the guard's own head model (objs[6], DG_MDL lx..uz: about
 * 17 cm wide, 26 cm high, from the chin up), turned with the head part. It used to be a sphere
 * of 22 cm around the part's origin, the neck joint: it took in the neck, the collar and the
 * air beside the face. */

/* Added to the sides, front, back and top of the model's box (not to the chin): the picture
 * the player aims at is up to a frame older than the pose the shot is tested against. */
#define MGS_HEADSHOT_MARGIN 30

/* Nonzero when the segment from `from` to `to` passes through the box `lo`..`hi` (widened by the
 * margin) of the part with rotation `m` (4096 = 1, columns are the part's axes) at `t`. `*at`
 * (optional) is then where it enters, 0 at `from`, 1 at `to`. An empty box is never hit. */
int MgsHeadshotSegmentHitsBox(const int from[3], const int to[3], const short m[3][3], const int t[3],
                              const int lo[3], const int hi[3], double *at);

/* Nonzero when the hit kills at once: the feature is on, the bullet is the player's, the victim
 * is an enemy guard that registered a head, and the shot goes through that head. */
int MgsHeadshotLethal(int enabled, int player_bullet, int enemy_head, int line_hits);

#endif
