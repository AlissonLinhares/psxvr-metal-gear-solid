#ifndef MGS_VR_HEADSHOT_H
#define MGS_VR_HEADSHOT_H

/* Modern VR Experience, "Head shot (enemies only)": one player bullet through a guard's head
 * kills him. The head is a sphere around the origin of the guard's head part (objs[6]). */
#define MGS_HEADSHOT_RADIUS 220

/* Nonzero when the shot line, from `from` along `dir`, passes within `radius` of `head`.
 * A head more than `radius` behind `from` does not count. A zero `dir` never hits. */
int MgsHeadshotLineHitsHead(const int from[3], const int dir[3], const int head[3], int radius);

/* Nonzero when the hit kills at once: the feature is on, the bullet is the player's, the victim
 * is an enemy guard that registered a head, and the shot line goes through that head. */
int MgsHeadshotLethal(int enabled, int player_bullet, int enemy_head, int line_hits);

#endif
