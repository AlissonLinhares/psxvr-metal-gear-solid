#ifndef MGS_CHD_H
#define MGS_CHD_H

#include <stdint.h>

/* A CHD image of a disc with one raw data track (MAME's chdman createcd), read with libchdr. */
typedef struct MgsChd MgsChd;

/* NULL when the image cannot be used; *problem then says why. */
MgsChd *MgsChdOpen(const char *path, const char **problem);
uint32_t MgsChdSectors(const MgsChd *chd);
/* Copies one whole 2352-byte sector. 0 on success. Not thread safe. */
int MgsChdRead(MgsChd *chd, uint32_t sector, unsigned char *raw);
void MgsChdClose(MgsChd *chd);

#endif
