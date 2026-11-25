#ifndef MGS_BONUS_ITEMS_H
#define MGS_BONUS_ITEMS_H

void MgsBonusItemsConfigure(int enabled);
int MgsBonusItemsEnabled(void);

/* Re-arm after a new inventory or a successfully loaded save. */
void MgsBonusItemsReset(void);
void MgsBonusItemsKeepLoadedInventory(void);

/* Called before the first campaign stage script and its checkpoint snapshot. */
int MgsBonusItemsApply(const char *stage);

/* Developer option: every weapon (and the SOCOM suppressor) owned with full ammunition,
   topped up again at each campaign stage load. Disabled-equipment stages are left alone. */
void MgsAllWeaponsConfigure(int enabled);
int MgsAllWeaponsEnabled(void);
int MgsAllWeaponsApply(const char *stage);

/*
 * VERY EASY replaces the FA-MAS with the MP5 SD. With all weapons on, VR offers both: a weapon
 * request with this bit picks the FA-MAS (MgsFamasRequest strips it); any other FA-MAS slot
 * request picks the MP5 SD again.
 */
#define MGS_FAMAS_REQUEST 64
int MgsFamasRequest(int weapon);
int MgsFamasIsMp5(int game_level);

#endif
