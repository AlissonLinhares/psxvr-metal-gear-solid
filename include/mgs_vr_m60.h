#ifndef MGS_VR_M60_H
#define MGS_VR_M60_H

/*
 * VR bonus weapon: the M60 machine gun (no tripod), held in the hands.
 *
 * It is not one of the game's weapon slots (GM_Weapons). The renderer feeds it itself, like the
 * second gun of dual wield (vr_firearm.gd self_fed): it always travels as the VR "second weapon"
 * with the code MGS_VR_M60, and the game fires the rounds it reports along its barrel
 * (chara/snake/vr_m60.c on foot; the jeep gunners of s19a / s19b in the final escape, where it
 * replaces the jeep's mounted gun). Endless ammunition, no magazine, no reload.
 *
 * It exists only while Snake mans the escape jeep (its mounted gun is gone in VR: the M60 is
 * the gun there); the renderer hangs it on the chest then. Held earlier it could shoot the
 * garage's drums and skip the scene, so there is no other way to get it (no box, not "all
 * weapons").
 */

/* Native code of the M60 in the VR second-weapon exchange; above every GM_Weapons slot. */
#define MGS_VR_M60 11
/* View flag: the M60 may be held now (manning the jeep). */
#define MGS_VR_VIEW_M60 (1u << 20)
/* The tunnel (s19b) is built at half size: road, jeeps, soldiers and Snake are all scaled by
 * 0.5 (EscapeRoadScale, jeep_sne.c). The renderer halves the world scale there, or the player
 * stood twice too tall in it (Alisson 2026-12-14: "a giant shooting tiny characters"). */
#define MGS_VR_VIEW_M60_HALF (1u << 21)
/* Snake mans the escape jeep (s19a/s19b gunner): the renderer rides with him on the jeep (no
 * room-scale jumps, the eye not the road decides the height, the jeep's turns turn the view). */
#define MGS_VR_VIEW_M60_GUNNER (1u << 22)
/* The jeep's mounted gun shot (sound/g_sound.h SE_SHOT_E02: s19a props_snake.c, s19b jeep_sne.c). */
#define MGS_VR_M60_SE 46
/* Muzzle flash size in percent (the other VR guns: MGS_VR_FLASH_SCALE 35). */
#define MGS_VR_M60_FLASH_SCALE 140
/* Rounds taken per native frame at most (the reply carries up to 8). */
#define MGS_VR_M60_SHOTS_MAX 8
/* Forget the session state (gunner); tests and a new process. */
void MgsVrM60Reset(void);

/* A jeep gunner (s19a / s19b) runs this game frame; it counts for this frame and the next one.
 * `half_scale`: its scene is built at half size (the s19b tunnel). */
void MgsVrM60MarkGunner(int tick, int half_scale);
int MgsVrM60Gunner(int tick);

/* The M60 may be held now: only manning the jeep. */
int MgsVrM60Available(int tick);
/* View flags for the renderer (MGS_VR_VIEW_M60, _GUNNER, _HALF). */
unsigned MgsVrM60ViewFlags(int tick);

/*
 * The tunnel road (s19b jeep_srl.c) is a ring of 16 pieces; `relative` counts from the piece
 * placed last, farthest ahead (0), past the jeep (about 8) to the oldest, farthest behind (15).
 * The original draws 4..11 (four each side of the jeep). VR draws two more on each side
 * (2..13, six and six): in the headset the pieces appearing far up the tunnel showed (Alisson
 * 2026-12-14, who asked for six ahead and six behind). Every piece is placed when recycled.
 */
#define MGS_VR_M60_ROAD_MORE 2
int MgsVrM60RoadShown(int relative, int vr);

/* The M60's native flash size (percent) and how far ahead its smoke starts (native units) at
 * frame `tick`: halved in the half-size tunnel, so the flame keeps its real size there
 * (Alisson 2026-12-15: "in the jeep the flame is almost the size of the screen"). */
int MgsVrM60FlashScale(int tick);
int MgsVrM60SmokeAhead(int tick);

/* Rounds the M60 fired, given the second weapon the renderer named: at most MGS_VR_M60_SHOTS_MAX
 * of them; 0 when that is not the M60. take() consumes the reported rounds (MgsVrTakeSecondShots). */
int MgsVrM60Shots(int second_weapon, int (*take)(void));

#endif
