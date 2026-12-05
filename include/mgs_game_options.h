#ifndef MGS_GAME_OPTIONS_H
#define MGS_GAME_OPTIONS_H

void MgsGameOptionsConfigure(int auto_card);
/*
 * VR: the card key sits in a hip holster. Like --auto-card, the game's "is the card equipped"
 * checks (doors) then pass while a card is owned; the door's own level check is unchanged.
 */
void MgsGameOptionsSetHolsteredCard(int holstered);
int MgsAutoCardOperand(const char *expression, int value, int compared_value);
/*
 * VR: the handkerchief sits in a hip holster. The dogs then smell it as if it were equipped
 * (okajima/dog/dog.c checks GM_Item == IT_Handkerchief).
 */
void MgsGameOptionsSetHolsteredHandkerchief(int holstered);
/* GM_Item, or the handkerchief while it is holstered and nothing else counts for the dogs. */
int MgsDogItem(int item);

#endif
