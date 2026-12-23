#include "mgs_chd.h"

#include <stdio.h>

/* mgs-chd-reader <image.chd> <new.bin>: writes the raw 2352-byte sectors of a CHD. The first-run
 * disc conversion of the portable launcher uses it (tools/prepare_player_content.py). */
int main(int argc, char **argv)
{
    unsigned char raw[2352];
    const char *problem = NULL;
    MgsChd *chd;
    FILE *output;
    int failed = 0;
    if (argc != 3) {
        fprintf(stderr, "Usage: mgs-chd-reader image.chd new.bin\n");
        return 64;
    }
    chd = MgsChdOpen(argv[1], &problem);
    if (!chd) {
        fprintf(stderr, "%s\n", problem);
        return 1;
    }
    output = fopen(argv[2], "wbx");
    if (!output) {
        fprintf(stderr, "Cannot create %s\n", argv[2]);
        MgsChdClose(chd);
        return 1;
    }
    for (uint32_t sector = 0; !failed && sector < MgsChdSectors(chd); ++sector)
        failed = MgsChdRead(chd, sector, raw) != 0 || fwrite(raw, 1, sizeof(raw), output) != sizeof(raw);
    failed |= fclose(output) != 0;
    MgsChdClose(chd);
    if (failed) {
        fprintf(stderr, "The CHD is damaged or the disk is full\n");
        remove(argv[2]);
        return 1;
    }
    return 0;
}
