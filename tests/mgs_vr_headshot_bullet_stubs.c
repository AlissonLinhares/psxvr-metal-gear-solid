/*
 * What okajima/bullet.c links to and mgs_vr_headshot_bullet_test.c does not look at: drawing,
 * sound and the actor list. No headers here on purpose: the stubs take any arguments. An
 * unresolved symbol after a game change belongs in this list.
 */
#define NOTHING(name) int name() { return 0; }

NOTHING(AN_BulletSmoke)
NOTHING(AN_FamasFlash)
NOTHING(AN_HeavyFlash)
NOTHING(AN_RecoilSmoke)
NOTHING(AN_SocomFlash)
NOTHING(ApplyRotMatrix)
NOTHING(ApplyRotMatrixLV)
NOTHING(DG_DequeuePrim)
NOTHING(DG_FreePrim)
NOTHING(DG_GetTexture)
NOTHING(DG_MakePrim)
NOTHING(DG_PutVector)
NOTHING(DG_QueuePrim)
NOTHING(DG_ReflectMatrix)
NOTHING(DG_RotVector)
NOTHING(DG_RotatePos)
NOTHING(DG_SetPos)
NOTHING(GM_GetNoiseSound)
NOTHING(GM_SeSet)
NOTHING(GM_SeSet2)
NOTHING(GV_DirVec2)
NOTHING(GV_NewActor)
NOTHING(GV_RandU)
NOTHING(GV_SetNamedActor)
NOTHING(GV_StrCode)
NOTHING(GV_VecDir2)
NOTHING(GV_VecLen3)
NOTHING(HZD_GetOnlineHazard)
NOTHING(HZD_GetOnlineHazardAtr)
NOTHING(HZD_GetOnlinePoint)
NOTHING(HZD_NormalVector)
NOTHING(HZD_OnlineHazardCheck)
NOTHING(MgsGodotRegisterLamp)
NOTHING(MgsSquareRoot0)
NOTHING(MgsVrAimRay)
NOTHING(MgsVrEffect)
NOTHING(NewSpark)
NOTHING(ReadRotMatrix)
NOTHING(Square0)

int  GM_GameStatus, GM_NoiseLength, GM_NoisePower;
char linkvarbuf[1024];
