#ifndef MGS_CONTROLLER_PORTS_H
#define MGS_CONTROLLER_PORTS_H

void MgsControllerPortsInit(void);
/* Port 2 mirrors port 1 while the game offers the second controller (Psycho Mantis). */
void MgsControllerPortsMerge(void);

#endif
