/*
 * What the weapons' own sources link to and mgs_vr_shot_casing_test.c does not look at:
 * drawing, sound, collision and the actors of other weapons. No headers here on purpose: the
 * stubs take any arguments. An unresolved symbol after a game change belongs in this list.
 */
#define NOTHING(name) int name() { return 0; }

NOTHING(ApplyMatrixSV)
NOTHING(DG_DequeuePrim)
NOTHING(DG_FreePrim)
NOTHING(DG_PutVector)
NOTHING(DG_QueuePrim)
NOTHING(DG_ReflectMatrix)
NOTHING(DG_RotVector)
NOTHING(DG_RotatePos)
NOTHING(GCL_SaveLinkVar)
NOTHING(GM_CheckPlayerStatusFlag)
NOTHING(GM_ConfigObjectRoot)
NOTHING(GM_FreeObject)
NOTHING(GM_GetNoiseSound)
NOTHING(GM_HeadshotOnlineCheck)
NOTHING(GM_SeenHeads)
NOTHING(GM_SetHeadshotPicture)
NOTHING(GM_MoveTarget)
NOTHING(GM_OnlineTargetCheck)
NOTHING(GM_PowerTarget)
NOTHING(GM_SeSet)
NOTHING(GM_SeSet2)
NOTHING(GM_SetHeadshotBullet)
NOTHING(GM_SetPowerTarget)
NOTHING(GM_SetTarget)
NOTHING(GV_AddVec3)
NOTHING(GV_DestroyOtherActor)
NOTHING(GV_NearExp4)
NOTHING(GV_SubVec3)
NOTHING(GV_VecLen3)
NOTHING(HZD_GetOnlineHazard)
NOTHING(HZD_GetOnlineHazardAtr)
NOTHING(HZD_GetOnlinePoint)
NOTHING(HZD_NormalVector)
NOTHING(HZD_OnlineHazardCheck)
NOTHING(MgsCameraBulletWeapon)
NOTHING(MgsSoldierRange)
NOTHING(NewBlast)
NOTHING(NewChaffGrd)
NOTHING(NewPadVibration)
NOTHING(NewRifleSight)
NOTHING(NewSpark)
NOTHING(NewStanBlast)
NOTHING(NewStnSight)
NOTHING(is_disable_item)
NOTHING(menu_weapon_isWeaponDisabled_8003DF30)
NOTHING(sd_set_cli)

/* Data the sources read, all zero. */
int GM_BombSeg, GM_CurrentMap, GM_GameStatus, GM_NoiseLength, GM_NoisePower, GM_PlayerStatus, GM_WeaponChanged;
int GV_Clock, GV_Time, DG_CurrentGroupID;
int amissile_alive_8009F490, bakudan_count_8009F42C, counter_8009F448;
void *GM_PlayerBody, *GM_lpfnBombHoming, *target_800BDF00;
long long GM_NoisePosition, GM_PlayerPosition;
long long DG_Chanls[64], GM_Camera[64], GM_SnakeCamera[64], blast_data_8009F4B8[64], gSnakeEquips_8009EF8C[64];
