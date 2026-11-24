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

#endif
