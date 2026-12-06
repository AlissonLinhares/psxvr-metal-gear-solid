#ifndef MGS_FIRST_PERSON_H
#define MGS_FIRST_PERSON_H

/*
 * Forced first-person gameplay view.
 *
 * The recovered camera system keeps computing its original third-person,
 * corner and wall cameras; only the final view handed to the renderer is
 * replaced with Snake's eye while ordinary gameplay is running. Cutscenes,
 * scripted event cameras and native subjective views keep the original
 * camera. Gameplay state is untouched: hiding the player body is a
 * presentation-only filter applied when objects are drawn.
 */

void MgsFirstPersonConfigure(int enabled);
int MgsFirstPersonEnabled(void);

/* The camera system publishes, once per frame, which object set it hides. */
void MgsFirstPersonSetHiddenObjects(const void *objects);
/* Same, with the body's size so objects attached to its parts are hidden too. */
void MgsFirstPersonSetHiddenBody(const void *objects, unsigned bytes);
/* objects: a DG_OBJS; root: its root matrix (held weapons point into the body). */
int MgsFirstPersonHidesObjects(const void *objects, const void *root);
/* 1 when a root matrix (of a prim or an object set) lies inside the hidden body. */
int MgsFirstPersonHidesMatrix(const void *root);
/* 1 only for the player's own body (not for weapons or items attached to it). */
int MgsFirstPersonIsBody(const void *objects);
/*
 * One part of another object set hidden on its own (VR torture: Snake's head, where the eye
 * sits; the rest of his body stays visible). NULL clears it.
 */
void MgsFirstPersonSetHiddenPart(const void *objects, int part);
int MgsFirstPersonHidesPart(const void *objects, int part);

#endif
