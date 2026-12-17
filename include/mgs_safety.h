#ifndef MGS_SAFETY_H
#define MGS_SAFETY_H

/* disc_path is a CUE, or the raw image itself (CHD, or BIN, IMG, ISO with 2352-byte sectors). */
int MgsSafetyConfigure(const char *disc_path);
/* The validated image and the bytes it stores per sector (2352, or 2448 with subchannel data). */
const char *MgsSafetyImagePath(void);
int MgsSafetyImageStride(void);
int MgsSafetyImageIsChd(void);
int MgsSafetyDiscNumber(void);
int SafetyCheck(int minute, int second, int sector);

#endif
