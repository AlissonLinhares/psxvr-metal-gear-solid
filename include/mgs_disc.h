#ifndef MGS_DISC_H
#define MGS_DISC_H

int MgsDiscConfigure(const char *initial_disc, const char *disc_two);
void MgsDiscChangeOpen(void);
void MgsDiscChangeClose(void);
void MgsDiscSetDiscOne(const char *disc_one);
int MgsDiscInsert(int disc_no);

#endif
