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
int MgsFirstPersonHidesObjects(const void *objects);

#endif
