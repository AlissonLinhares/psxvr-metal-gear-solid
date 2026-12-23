/*
 * What the s19a guards' ears and brain link to and mgs_modern_hearing_s19_test.c does not look at.
 * No headers here on purpose: the stubs take any arguments. An unresolved symbol after a game
 * change belongs in this list.
 */
#define NOTHING(name) int name() { return 0; }

NOTHING(AsiatoCheck)
NOTHING(AsiatoPos)
NOTHING(CleanAsiato)
NOTHING(GM_OnlineTargetCheckAny)
NOTHING(GV_AddVec3)
NOTHING(GV_DiffDirAbs)
NOTHING(GV_NearExp2)
NOTHING(GV_RandU)
NOTHING(GV_SubVec3)
NOTHING(GV_VecDir2)
NOTHING(GV_VecLen3)
NOTHING(HZD_GetAddress)
NOTHING(HZD_InsideZone)
NOTHING(HZD_Navigate)
NOTHING(HZD_OnlineHazardCheck)
NOTHING(HZD_ReachTo)
NOTHING(HZD_ZoneDistance)
NOTHING(MgsVrEnabled)
NOTHING(NearAsiato)
NOTHING(NextAsiato)
NOTHING(SearchNearAsiato)
NOTHING(mgs_fprintf)
NOTHING(s19a_800D092C)
NOTHING(s19a_800D17B4)
NOTHING(s19a_800D1C24)
NOTHING(s19a_800D1C84)
NOTHING(s19a_800D1CB0)
NOTHING(s19a_800D649C)
NOTHING(s19a_800D65D4)
NOTHING(s19a_800D6620)
NOTHING(s19a_800D6698)

/* Data the sources read, all zero. */
int S19EyeLength, S19_PlayerAddress, S19_PlayerMap;
long long S19_PlayerPosition;
long long S19_Command[256], S19AttackChance[8], S19AttackDelay[8], S19AttackFlags[32];
