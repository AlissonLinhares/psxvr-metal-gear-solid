#include "mgs_chd.h"

#include <stdio.h>
#include <string.h>

/* mgs_chd_test <image.chd> <image.bin>: every sector of both must be equal, in order and jumping. */
int main(int argc, char **argv)
{
    unsigned char expected[2352], actual[2352];
    const char *problem = NULL;
    uint32_t sectors;
    MgsChd *chd;
    FILE *bin;
    if (argc != 3 || !(bin = fopen(argv[2], "rb")))
        return 64;
    chd = MgsChdOpen(argv[1], &problem);
    if (!chd) {
        fprintf(stderr, "%s\n", problem);
        return 2;
    }
    sectors = MgsChdSectors(chd);
    if (_fseeki64(bin, 0, SEEK_END) || _ftelli64(bin) != (int64_t)sectors * 2352) {
        fprintf(stderr, "%u sectors is the wrong length\n", sectors);
        return 1;
    }
    for (uint32_t pass = 0; pass < 2; ++pass)
        for (uint32_t step = 0; step < (pass ? sectors / 7 : sectors); ++step) {
            uint32_t sector = pass ? (uint32_t)((uint64_t)step * 7919 % sectors) : step;
            if (_fseeki64(bin, (int64_t)sector * 2352, SEEK_SET) || fread(expected, 1, 2352, bin) != 2352 ||
                MgsChdRead(chd, sector, actual) != 0 || memcmp(expected, actual, 2352)) {
                fprintf(stderr, "sector %u differs\n", sector);
                return 1;
            }
        }
    if (MgsChdRead(chd, sectors, actual) == 0)
        return 1;
    MgsChdClose(chd);
    fclose(bin);
    printf("%u CHD sectors equal the raw image.\n", sectors);
    return 0;
}
