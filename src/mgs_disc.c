#include "mgs_disc.h"
#include "mgs_safety.h"

#include <psyz/cd.h>
#include <stdio.h>
#include <stdlib.h>

static const char *first_disc;
static const char *second_disc;
static int changing_disc;

/* Validates the image (CUE, or a raw BIN/IMG/ISO) and puts it in the virtual drive. */
static int LoadDisc(const char *path)
{
    if (MgsSafetyConfigure(path) != 0)
        return -1;
    return Psyz_CdSetRawImage(MgsSafetyImagePath(), MgsSafetyImageStride());
}

int MgsDiscConfigure(const char *initial_disc, const char *disc_two)
{
    second_disc = disc_two;
    changing_disc = 0;
    return LoadDisc(initial_disc);
}

void MgsDiscChangeOpen(void)
{
    if (!second_disc)
    {
        fputs("[native] The original campaign requested Disc 2. Supply --disc-two <Integral Disc 2 image>.\n", stderr);
        exit(EXIT_FAILURE);
    }
    Psyz_CdShellOpen(1);
    changing_disc = 1;
    puts("[native] Original disc-change actor opened the virtual drive.");
}

void MgsDiscChangeClose(void)
{
    if (!changing_disc)
        return;
    if (LoadDisc(second_disc) != 0)
    {
        fprintf(stderr, "[native] Could not insert Disc 2: %s\n", second_disc);
        exit(EXIT_FAILURE);
    }
    changing_disc = 0;
    Psyz_CdShellOpen(0);
    puts("[native] Disc 2 inserted. Press Start at the original disc-change screen.");
}

void MgsDiscSetDiscOne(const char *disc_one)
{
    first_disc = disc_one;
}

int MgsDiscInsert(int disc_no)
{
    const char *path = disc_no == 2 ? second_disc : disc_no == 1 ? first_disc : NULL;
    if (!path)
    {
        fprintf(stderr, "[native] The original campaign requested Disc %d. Supply %s.\n", disc_no,
                disc_no == 2 ? "--disc-two <Integral Disc 2 image>" : "--disc <Integral Disc 1 image>");
        exit(EXIT_FAILURE);
    }
    Psyz_CdShellOpen(1);
    if (LoadDisc(path) != 0)
    {
        fprintf(stderr, "[native] Could not insert Disc %d: %s\n", disc_no, path);
        exit(EXIT_FAILURE);
    }
    changing_disc = 0;
    Psyz_CdShellOpen(0);
    printf("[native] Disc %d inserted without the disc-change screen.\n", disc_no);
    return 0;
}
