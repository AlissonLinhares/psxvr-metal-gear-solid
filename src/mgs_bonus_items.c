#include "mgs_native.h"
#include "mgs_bonus_items.h"

#include "game/game.h"
#include "libgcl/libgcl.h"

#include <stdio.h>
#include <string.h>

static int enabled;
static int pending;
static int all_weapons;
static int famas_picked;
static int all_weapons_vr;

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

int MgsFamasRequest(int weapon) {
  if (weapon == (WP_Famas | MGS_FAMAS_REQUEST) && all_weapons) {
    famas_picked = 1;
    return WP_Famas;
  }
  if (weapon == WP_Famas)
    famas_picked = 0;
  return weapon;
}

void MgsAllWeaponsConfigureVr(int vr) { all_weapons_vr = vr != 0; }

int MgsBothRiflesOffered(int game_level) { return all_weapons && (game_level < 0 || all_weapons_vr); }

int MgsFamasIsMp5(int game_level) {
  return (game_level < 0 || MgsBothRiflesOffered(game_level)) && !famas_picked;
}

/* Ammunition caps used when the stage scripts have not set one yet (normal difficulty values). */
static const short fallback_max[WP_Max] = {
    [WP_Socom] = 75,    [WP_Famas] = 300,   [WP_Grenade] = 8,      [WP_Nikita] = 20,
    [WP_Stinger] = 20,  [WP_Claymore] = 8,  [WP_C4] = 16,          [WP_StunGrenade] = 8,
    [WP_ChaffGrenade] = 8, [WP_Rifle] = 60,
};

/* Item caps when the stage scripts have not set one (ration, cold medicine, diazepam). */
static const short consumable_max[3] = {5, 3, 3};
#define CARD_LEVEL_MAX 7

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
  /* Every item too (the timer bomb is left out: owning it starts its countdown). Consumables
   * are filled to their cap, the card key to the highest level. */
  for (int i = 0; i < IT_Max; ++i) {
    if (i == IT_TimerBomb)
      continue;
    /* 0 is the suppressor fitted on the SOCOM (weapon/socom.c): owned, not to be re-granted. */
    if (i == IT_Suppressor && GM_Items[i] == 0)
      continue;
    short wanted = 1;
    if (i >= IT_Ration && i <= IT_Diazepam) {
      short *max = &GM_ItemsMax[i - IT_Ration];
      if (*max <= 0) {
        *max = consumable_max[i - IT_Ration];
        GCL_SaveLinkVar(max);
      }
      wanted = *max;
    } else if (i == IT_Card) {
      wanted = CARD_LEVEL_MAX;
    }
    short *item = &GM_Items[i];
    if (*item < wanted) {
      *item = wanted;
      GCL_SaveLinkVar(item);
      ++changed;
    }
  }
  printf("[native] Developer option all weapons and items: stage=%s, refilled=%d.\n", stage, changed);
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
