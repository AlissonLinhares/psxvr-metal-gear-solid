#include "mgs_chd.h"

#include <libchdr/chd.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* A CHD frame is a raw sector followed by its subchannel data. */
enum { SECTOR_BYTES = 2352, FRAME_BYTES = 2448, MAX_HUNK_BYTES = 1024 * FRAME_BYTES };

struct MgsChd {
    FILE *file;
    chd_file *image;
    uint32_t sectors, frames_per_hunk, hunk;
    int hunk_valid;
    unsigned char *data;
};

static const char *Track(MgsChd *chd)
{
    char text[256], type[32];
    int number, frames;
    const chd_header *header = chd_get_header(chd->image);
    uint32_t size = 0;
    if (chd_get_metadata(chd->image, CDROM_TRACK_METADATA2_TAG, 0, text, sizeof(text) - 1, &size, NULL, NULL) != CHDERR_NONE &&
        chd_get_metadata(chd->image, CDROM_TRACK_METADATA_TAG, 0, text, sizeof(text) - 1, &size, NULL, NULL) != CHDERR_NONE)
        return "this CHD is not a CD image. Create it from a raw image of the disc with: chdman createcd";
    text[size < sizeof(text) ? size : sizeof(text) - 1] = 0;
    if (sscanf(text, "TRACK:%d TYPE:%31s SUBTYPE:%*s FRAMES:%d", &number, type, &frames) != 3 || number != 1)
        return "this CHD has an invalid track description";
    if (chd_get_metadata(chd->image, CDROM_TRACK_METADATA2_TAG, 1, text, sizeof(text) - 1, &size, NULL, NULL) == CHDERR_NONE ||
        chd_get_metadata(chd->image, CDROM_TRACK_METADATA_TAG, 1, text, sizeof(text) - 1, &size, NULL, NULL) == CHDERR_NONE)
        return "this CHD has more than one track; the Integral discs have one";
    if (strcmp(type, "MODE2_RAW") != 0)
        return "this CHD was made from an image without raw sectors, so the sound of the game's movies is missing. "
               "Create it from a raw image (CUE/BIN) of the same disc";
    if (header->unitbytes != FRAME_BYTES || !header->hunkbytes || header->hunkbytes % FRAME_BYTES ||
        header->hunkbytes > MAX_HUNK_BYTES || frames <= 0 || (uint64_t)frames * FRAME_BYTES > header->logicalbytes)
        return "this CHD has an invalid layout";
    chd->sectors = (uint32_t)frames;
    chd->frames_per_hunk = header->hunkbytes / FRAME_BYTES;
    chd->data = malloc(header->hunkbytes);
    return chd->data ? NULL : "there is not enough memory for this CHD";
}

MgsChd *MgsChdOpen(const char *path, const char **problem)
{
    chd_error error;
    MgsChd *chd = calloc(1, sizeof(*chd));
    if (!chd) {
        *problem = "there is not enough memory for this CHD";
        return NULL;
    }
    chd->file = fopen(path, "rb");
    if (!chd->file)
        *problem = "cannot open the disc image";
    else if ((error = chd_open_file(chd->file, CHD_OPEN_READ, NULL, &chd->image)) != CHDERR_NONE) {
        chd->image = NULL;
        *problem = error == CHDERR_REQUIRES_PARENT ? "this CHD only stores the differences from another CHD. Use a complete one"
                                                   : "this CHD is damaged or uses an unsupported format";
    } else
        *problem = Track(chd);
    if (*problem) {
        MgsChdClose(chd);
        return NULL;
    }
    return chd;
}

uint32_t MgsChdSectors(const MgsChd *chd)
{
    return chd->sectors;
}

int MgsChdRead(MgsChd *chd, uint32_t sector, unsigned char *raw)
{
    uint32_t hunk = sector / chd->frames_per_hunk;
    if (sector >= chd->sectors)
        return -1;
    if (!chd->hunk_valid || chd->hunk != hunk) {
        chd->hunk_valid = chd_read(chd->image, hunk, chd->data) == CHDERR_NONE;
        chd->hunk = hunk;
        if (!chd->hunk_valid)
            return -1;
    }
    memcpy(raw, chd->data + sector % chd->frames_per_hunk * FRAME_BYTES, SECTOR_BYTES);
    return 0;
}

void MgsChdClose(MgsChd *chd)
{
    if (!chd)
        return;
    if (chd->image)
        chd_close(chd->image);
    if (chd->file)
        fclose(chd->file);
    free(chd->data);
    free(chd);
}
