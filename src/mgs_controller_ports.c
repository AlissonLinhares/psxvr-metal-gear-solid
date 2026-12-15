#include "mgs_native.h"
#include "mgs_controller_ports.h"
#include "game/game.h"
#include <psyz/input.h>

/*
 * RE:INTEGRAL has one controller port. Psycho Mantis's "move the controller to port 2"
 * trick is gone: there is no host swap, no F2 / L3+R3 shortcut and no on-screen port
 * prompt. While the game offers the second port, port 1 simply is the second controller.
 */
void MgsControllerPortsInit(void)
{
    Psyz_PadsSetHostPortSwap(0);
}

/*
 * Called by libdg/dgd.c right after the pads are read (mgs-mantis-one-port.patch).
 * Pads 0/1 are the configured views of ports 1/2 and pads 2/3 their raw views: port 2
 * mirrors port 1, so every reader that picks port 2 (Mantis, Meryl, Snake, the scope)
 * gets the player's input, and the game knows the "second controller" is in use from
 * the first frame. Mantis then never reads the player's mind and never waits for a swap.
 */
void MgsControllerPortsMerge(void)
{
    if (!(GM_PlayerStatus & PLAYER_SECOND_AVAILABLE))
        return;
    GV_PadData[1] = GV_PadData[0];
    GV_PadData[3] = GV_PadData[2];
    GM_PlayerStatus |= PLAYER_SECOND_CONTROLLER;
}
