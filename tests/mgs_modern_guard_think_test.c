/*
 * Modern VR, the common guards' own brain (enemy/think.c) with the real options:
 *  - "Increase soldiers' and cameras' vision and attack range": a guard who sees Snake from afar
 *    stops chasing and shoots from there. The option used to scale only the sight and the firing
 *    range, and the chase distance (2.5 to 5.8 m) kept him from ever attacking from farther
 *    (Alisson 2026-12-23).
 *  - "Soldiers more sensitive to noise": an explosion raises the alarm by the original path,
 *    so does a shot less than 20 m away; a farther one is investigated.
 * With the options off every case is the original game.
 */
#include "mgs_native.h"
#include "../vendor/mgs/source/enemy/think.c"
#undef printf
#undef fprintf
#include "mgs_vr_experience.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

ENEMY_COMMAND EnemyCommand;
unsigned int  COM_GameStatus;
SVECTOR       COM_PlayerPositionOne[8];
int           COM_PlayerMapOne[8], COM_PlayerAddressOne[8];
int           COM_VibTime, COM_PlayerMap, COM_SHOOTRANGE;
int           GM_AlertLevel, GM_NoisePower, GM_PlayerStatus, GV_Time;
SVECTOR       GM_NoisePosition, GM_PlayerPosition;
CONTROL      *GM_WhereList[96];

#define ATTACK 9
#define CHASE 8
#define ALARM 255

static WatcherWork guard;
static MAP         map;
static HZD_HDL     hzd;
static HZD_DEF     def;
static HZD_ZON     zones[8];

static void Guard(int think2, int think3, int distance, int sees, int chase_dis)
{
    memset(&guard, 0, sizeof(guard));
    map.hzd = &hzd;
    hzd.def = &def;
    def.zones = zones;
    GM_WhereList[0] = &guard.control;
    guard.control.map = &map;
    guard.think1 = 1;
    guard.think2 = think2;
    guard.think3 = think3;
    guard.sn_dis = distance;
    guard.vision.field_B92 = sees;
    guard.field_BFC = chase_dis;
    guard.field_B7C = 0xFF;
    guard.field_C04 = 0x0101; /* another zone than Snake's */
    COM_PlayerAddressOne[0] = 0x0202;
    COM_SHOOTRANGE = 4500; /* 4 m of sight + 500, as in Alisson's log */
    GV_Time = 0;           /* the guard's turn to check the chase distance */
    GM_NoisePower = 0;
}

/* A chasing guard: does he start the attack this frame? */
static int ChaseAttacks(int distance, int sees, int chase_dis)
{
    Guard(CHASE, 0, distance, sees, chase_dis);
    s00a_command_800CE0B8(&guard);
    return guard.think2 == ATTACK;
}

/* An attacking guard: does he stay, or run after Snake again? */
static int AttackStays(int distance, int sees, int chase_dis)
{
    Guard(ATTACK, 0, distance, sees, chase_dis);
    s00a_command_800CDE90(&guard);
    return guard.think2 == ATTACK;
}

static int Shoots(int distance, int sees)
{
    Guard(ATTACK, 27, distance, sees, 2500);
    guard.count3 = 33;
    return Think3_AttackSetup_800CCE08(&guard) == TH3_ATTACK_HANDGUN;
}

static const int chase[] = {2500, 3500, 4000, 5000, 5500, 5600, 5700, 5800};

static void TestRangeOff(unsigned options)
{
    MgsVrExperienceConfigure(options);
    for (unsigned i = 0; i < sizeof chase / sizeof chase[0]; i++)
    {
        int dis = chase[i];

        assert(ChaseAttacks(dis - 1, 2, dis));
        assert(ChaseAttacks(dis - 1, 0, dis) == (dis >= 0xFA0));
        assert(!ChaseAttacks(dis, 2, dis));
        assert(!ChaseAttacks(12000, 2, dis));
        assert(AttackStays(dis, 2, dis));
        assert(!AttackStays(dis + 1001, 2, dis));
        assert(!AttackStays(12000, 2, dis));
    }
    assert(Shoots(4499, 2) && !Shoots(4500, 2) && !Shoots(3000, 1));
}

static void TestRangeOn(unsigned options)
{
    MgsVrExperienceConfigure(options);
    for (unsigned i = 0; i < sizeof chase / sizeof chase[0]; i++)
    {
        int dis = chase[i];

        /* He sees Snake 6 to 22 m away: attacks from there, keeps attacking and fires. */
        for (int far_away = 6000; far_away < 22500; far_away += 1500)
        {
            assert(ChaseAttacks(far_away, 2, dis));
            assert(AttackStays(far_away, 2, dis));
            assert(Shoots(far_away, 2));
        }
        /* Not seen, only suspected ("?"), or beyond the range: the original chase. */
        assert(!ChaseAttacks(12000, 0, dis) && !ChaseAttacks(12000, 1, dis));
        assert(!AttackStays(12000, 0, dis) && !AttackStays(12000, 1, dis));
        assert(!ChaseAttacks(22500, 2, dis) && !AttackStays(22500, 2, dis) && !Shoots(22500, 2));
        /* Near him nothing changes. */
        assert(ChaseAttacks(dis - 1, 2, dis));
        assert(ChaseAttacks(dis - 1, 0, dis) == (dis >= 0xFA0));
    }
}

/* A guard who heard the noise in the air reacts for two seconds: does he raise the alarm? */
static int NoiseRaisesAlarmAt(int power, int shot, int distance)
{
    Guard(0, 0, 9000, 0, 2500);
    GM_NoisePosition.vx = distance;
    GM_NoisePower = shot ? MgsHearingShot(power, distance, 0, 0, GV_Time) : power;
    s00a_command_800CB504(&guard);
    for (int frame = 0; frame < 60 && guard.alert_level != ALARM; frame++, guard.count3++)
    {
        if (frame == 2)
            GM_NoisePower = 0; /* a shot's noise is over */
        if (guard.think2 == 7)
            s00a_command_800CDD80(&guard);
        else if (guard.think2 == 1 && guard.think3 == 6) /* startled by a shot */
            s00a_command_800CD8B0(&guard);
        else
            break;
    }
    return guard.alert_level == ALARM;
}

static int NoiseRaisesAlarm(int power, int shot) { return NoiseRaisesAlarmAt(power, shot, 3000); }

static void TestNoise(void)
{
    /* The original: an explosion always raises the alarm. */
    MgsVrExperienceConfigure(0);
    assert(NoiseRaisesAlarm(255, 0));
    /* The sensitive hearing keeps it, alone or with every other option. */
    MgsVrExperienceConfigure(MGS_MODERN_HEARING);
    assert(NoiseRaisesAlarm(255, 0));
    MgsVrExperienceConfigure(MGS_MODERN_ALL);
    assert(NoiseRaisesAlarm(255, 0));
    MgsVrExperienceConfigure(MGS_MODERN_ALL & ~MGS_MODERN_HEARING);
    assert(NoiseRaisesAlarm(255, 0));
    /* The original: a shot he hears raises the alarm, the PSG1's only makes him look. */
    MgsVrExperienceConfigure(0);
    assert(NoiseRaisesAlarm(200, 1) && !NoiseRaisesAlarm(100, 1));
    /* On: every unsuppressed firearm less than 20 m away raises it. */
    MgsVrExperienceConfigure(MGS_MODERN_HEARING);
    for (int distance = 999; distance < 20000; distance += 1000)
        assert(NoiseRaisesAlarmAt(200, 1, distance) && NoiseRaisesAlarmAt(100, 1, distance));
    /* A shot from afar is only investigated ("?"); so are footsteps. */
    MgsVrExperienceConfigure(MGS_MODERN_HEARING);
    MgsHearingReset();
    for (int distance = 20000; distance <= 32000; distance += 1000)
        assert(!NoiseRaisesAlarmAt(200, 1, distance) && guard.think2 == 1 && guard.think3 == 5);
    assert(!NoiseRaisesAlarm(100, 0) && guard.think2 == 1 && guard.think3 == 5);
}

int main(void)
{
    TestRangeOff(0);
    TestRangeOff(MGS_MODERN_ALL & ~MGS_MODERN_ENEMY_RANGE);
    TestRangeOn(MGS_MODERN_ENEMY_RANGE);
    TestRangeOn(MGS_MODERN_ALL);
    TestNoise();
    puts("mgs_modern_guard_think_test: ok");
    return 0;
}
