#include "mgs_native.h"
#include "mgs_bonus_items.h"

#include "game/game.h"
#include "libgcl/libgcl.h"

#include <stdio.h>
#include <string.h>

static int enabled;
static int pending;
static int all_weapons;

void MgsBonusItemsConfigure(int requested) {
  enabled = requested != 0;
  pending = enabled;
}

int MgsBonusItemsEnabled(void) { return enabled; }

void MgsBonusItemsReset(void) { pending = enabled; }
void MgsBonusItemsKeepLoadedInventory(void) { pending = 0; }

static int CampaignStage(const char *stage) {
  return stage && strlen(stage) >= 4 && (stage[0] == 's' || stage[0] == 'd') &&
         stage[1] >= '0' && stage[1] <= '9' && stage[2] >= '0' && stage[2] <= '9';
}

static int EquipmentDisabled(void) {
  for (int i = 0; i < IT_Max; ++i)
    if (GM_Items[i] < -1)
      return 1;
  for (int i = 0; i < WP_Max; ++i)
    if (GM_Weapons[i] < -1)
      return 1;
  return 0;
}

void MgsAllWeaponsConfigure(int requested) { all_weapons = requested != 0; }

int MgsAllWeaponsEnabled(void) { return all_weapons; }

/* Ammunition caps used when the stage scripts have not set one yet (normal difficulty values). */
static const short fallback_max[WP_Max] = {
    [WP_Socom] = 75,    [WP_Famas] = 300,   [WP_Grenade] = 8,      [WP_Nikita] = 20,
    [WP_Stinger] = 20,  [WP_Claymore] = 8,  [WP_C4] = 16,          [WP_StunGrenade] = 8,
    [WP_ChaffGrenade] = 8, [WP_Rifle] = 60,
};

int MgsAllWeaponsApply(const char *stage) {
  int changed = 0;
  if (!all_weapons || !CampaignStage(stage) || EquipmentDisabled())
    return 0;
  for (int i = 0; i < WP_Max; ++i) {
    short *max = &GM_WeaponsMax[i];
    short *ammo = &GM_Weapons[i];
    if (*max <= 0) {
      *max = fallback_max[i];
      GCL_SaveLinkVar(max);
    }
    if (*ammo != *max) {
      *ammo = *max;
      GCL_SaveLinkVar(ammo);
      ++changed;
    }
  }
  short *suppressor = &GM_Items[IT_Suppressor];
  if (*suppressor == -1 || *suppressor == 0) {
    *suppressor = 1;
    GCL_SaveLinkVar(suppressor);
    ++changed;
  }
  printf("[native] Developer option all weapons: stage=%s, refilled=%d.\n", stage, changed);
  return changed;
}

int MgsBonusItemsApply(const char *stage) {
  static const int items[] = {IT_Stealth, IT_Bandana};
  int granted = 0;
  MgsAllWeaponsApply(stage);
  if (!pending || !CampaignStage(stage))
    return 0;
  pending = 0;
  short ownership = (short)(1 | (EquipmentDisabled() ? IT_TYPE_DISABLED : 0));
  for (unsigned i = 0; i < sizeof(items) / sizeof(items[0]); ++i) {
    short *item = &GM_Items[items[i]];
    if (*item == -1 || *item == 0) {
      *item = ownership;
      GCL_SaveLinkVar(item);
      ++granted;
    }
  }
  printf("[native] Optional bonus inventory: stage=%s, granted=%d; select items "
         "through the original equipment menu.\n",
         stage, granted);
  return granted;
}
