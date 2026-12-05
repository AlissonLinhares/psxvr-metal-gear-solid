#include "mgs_native.h"
#include "mgs_game_options.h"
#include "game/game.h"

static int automatic_card;
static int holstered_card;
static int holstered_handkerchief;

void MgsGameOptionsConfigure(int auto_card)
{
    automatic_card = auto_card != 0;
}

void MgsGameOptionsSetHolsteredCard(int holstered)
{
    holstered_card = holstered != 0;
}

void MgsGameOptionsSetHolsteredHandkerchief(int holstered)
{
    holstered_handkerchief = holstered != 0;
}

int MgsDogItem(int item)
{
    return holstered_handkerchief ? IT_Handkerchief : item;
}

int MgsAutoCardOperand(const char *expression, int value, int compared_value)
{
    const unsigned char *token = (const unsigned char *)expression;
    if ((automatic_card || holstered_card) && GM_CardFlag > 0 && compared_value == IT_Card && token &&
        token[0] == 0x11 && token[1] == 0x80 && token[2] == 0 && token[3] == 0x1e)
        return IT_Card;
    return value;
}
