#ifndef MGS_VR_H
#define MGS_VR_H

/*
 * VR head tracking and smooth locomotion.
 *
 * The Godot renderer owns the OpenXR session. Once per native frame it
 * returns the headset's forward direction, the movement reference direction
 * (head or left controller) and the left thumbstick, all already converted
 * to native world axes. The native side only:
 *   - points the first-person gameplay view along the head direction, so the
 *     flat window mirrors the headset and audio/scripts see a sensible camera;
 *   - turns the pad origin to the movement reference, so stick-forward walks
 *     where the player looks (or points);
 *   - feeds the thumbstick into pad 0 as an analog stick, so Snake keeps his
 *     original sneak/walk/run thresholds and collision.
 * Snake's position, collision and animation remain fully native.
 */

enum {
    MGS_VR_POSE_VALID = 1u,     /* a headset pose is available this frame */
    MGS_VR_STICK_ACTIVE = 2u,   /* the VR thumbstick is outside its dead zone */
    MGS_VR_WALL_HOLD = 4u,      /* the wall button is held: press against the touched wall */
    MGS_VR_AIM_VALID = 8u,      /* the right controller is tracked: aim weapons with it */
    MGS_VR_MAG_EJECT = 16u,     /* event: the magazine was dropped (B) */
    MGS_VR_MAG_INSERT = 32u,    /* event: a new magazine was inserted and the slide racked */
    MGS_VR_PUNCHED = 64u,       /* event: an empty-hand punch was thrown */
    MGS_VR_FACE_VALID = 128u,   /* face[]: turn Snake towards the reaching hand (grabs) */
    MGS_VR_THROW = 256u,        /* event: the held guard was flung: throw him */
    MGS_VR_LOB_VALID = 512u,    /* lob_*: a grenade leaves the hand along this arc when thrown */
    MGS_VR_LENS = 1024u,        /* option: physical lenses replace the native scope views */
    MGS_VR_SCOPED = 2048u,      /* the eye is at the PSG1 scope: hand[]/aim[] are its line of sight */
    MGS_VR_LENS_RAY = 4096u,    /* photo camera at the eye: lob_from = lens, lob_step = direction * zoom */
    MGS_VR_SHUTTER = 8192u,     /* event: the photo camera's shutter was pressed */
    MGS_VR_USE = 16384u,        /* event: an empty hand (or the PAL key's) pulled the trigger (elevator buttons, PAL terminals) */
    MGS_VR_RECORD = 32768u      /* gameplay recording on; (flags >> 16) & 0x3fff = video part (mgs_vr_record.h) */
};
/* Top pose flag (outside the enum's int range): the card key is in a hip holster, doors take it as equipped. */
#define MGS_VR_CARD_HOLSTERED 0x80000000u
/* The handkerchief is in a hip holster: the dogs take it as equipped. */
#define MGS_VR_HANDKERCHIEF_HOLSTERED 0x40000000u

enum {
    MGS_VR_VIEW_GAMEPLAY = 1u,  /* the first-person gameplay view is driving the camera */
    MGS_VR_VIEW_CUTSCENE = 2u,  /* a demo (cutscene) owns the camera; any button skips in VR */
    MGS_VR_VIEW_VERY_EASY = 4u, /* the FA-MAS slot is the MP5 SD (VERY EASY, or all weapons) */
    MGS_VR_VIEW_BOTH_RIFLES = 16u, /* all weapons (any level): FA-MAS and MP5 SD both offered */
    MGS_VR_VIEW_FAMAS = 32u,    /* ... and the FA-MAS is the one picked */
    MGS_VR_VIEW_PHOTO = 64u,    /* a photo is being taken or saved: show the flat screen */
    MGS_VR_VIEW_CALM = 8u,      /* Diazepam is working: the sniper follows the hand at half speed */
    MGS_VR_VIEW_SUPPRESSED = 128u, /* the suppressor is fitted on the SOCOM */
    MGS_VR_VIEW_UNDERWATER = 256u, /* Snake's head is under water: no weapon can be held */
    MGS_VR_VIEW_TORTURE = 512u,    /* Ocelot's torture: fixed first-person eye, floating life/time panel */
    MGS_VR_VIEW_TORTURE_SCENE = 1024u, /* anywhere in the torture scene (cinema too): no hands */
    MGS_VR_VIEW_PAL_HOT = 2048u,   /* the PAL key's shape (GM_ShapeKeyState, menu/item.c): hot ... */
    MGS_VR_VIEW_PAL_COLD = 4096u,  /* ... or cold; neither = normal. The VR card follows it. */
    MGS_VR_VIEW_BOSS = 8192u,      /* a boss that Snake can grab (Ninja, Liquid) is here: a grab throws, never chokes */
    MGS_VR_VIEW_C4_SET = 16384u    /* C4 is set somewhere and has not gone off: its remote is still of use */
};
/* PAL key shape in the view flags: (flags >> MGS_VR_VIEW_PAL_SHIFT) & 3 = SHAPE_STATE_* (0 normal, 1 hot, 2 cold). */
#define MGS_VR_VIEW_PAL_SHIFT 11

typedef struct {
    unsigned flags;
    float forward[3];   /* head forward, native world axes, unit length */
    float move[2];      /* movement reference forward (x, z), native world axes */
    float stick[2];     /* left thumbstick, x right, y forward, -1..1 */
    float shift[2];     /* room-scale: move Snake by (x, z) native units, with collision */
    float aim[3];       /* right controller forward, native world axes, unit length */
    float hand[3];      /* right controller muzzle position, native world units */
    float face[2];      /* direction to face (x, z) while grabbing, native world axes */
    float punch[3];     /* fist position of the last punch, native world units */
    int requests[4];    /* weapon, item, item to use, magazine count; MGS_VR_KEEP = none */
    float lob_from[3];  /* grenade release point, native world units */
    float lob_step[3];  /* grenade velocity, native units per game frame */
    unsigned head_flags; /* MGS_VR_HEAD_VALID: head[] holds the headset position; MGS_VR_FIST_*: closed fists */
    float head[3];      /* headset (eye centre) position, native world units */
    unsigned worn;      /* items on beside GM_Item: bit id set = item id is on (MgsVrItemOn) */
    int second_weapon;  /* firearm in the other hand (weapon id, FA-MAS request bit kept); -1 none */
    unsigned second_shots; /* rounds that firearm fired since the last reply */
    float second_aim[3];   /* its barrel direction, native world axes, unit length */
    float second_hand[3];  /* its muzzle, native world units */
} MgsVrPose;
#define MGS_VR_HEAD_VALID 1u
/* head_flags: the left / right hand is a closed fist in play (empty hand, trigger + grip). */
#define MGS_VR_FIST_LEFT 2u
#define MGS_VR_FIST_RIGHT 4u

void MgsVrConfigure(int enabled);
int MgsVrEnabled(void);

/* Renderer side: latest pose received from the headset. */
void MgsVrSetPose(const MgsVrPose *pose);
int MgsVrGetPose(MgsVrPose *pose);

/* Camera side: whether VR drives the gameplay view, plus the native eye and facing. */
void MgsVrSetView(unsigned flags, const int eye[3], const int facing[2]);
void MgsVrGetView(unsigned *flags, int eye[3], int facing[2]);
/* Snake's body position (x, z) and the floor height under him (native units). */
void MgsVrSetBody(int x, int floor, int z);
void MgsVrGetBody(int body[3]);
/* Scene instance (Godot identity) of the weapon/item Snake holds, shown in the VR hand. */
void MgsVrSetHeldInstance(unsigned identity);
unsigned MgsVrTakeHeldInstance(void);
/* One-shot magazine events (MGS_VR_MAG_*) received since the last call. */
unsigned MgsVrTakeEvents(void);
/* Right-hand aim yaw in native angle units. */
int MgsVrAimDirection(int *yaw);
#define MGS_VR_KEEP (-2)
enum { MGS_VR_REQ_WEAPON, MGS_VR_REQ_ITEM, MGS_VR_REQ_USE, MGS_VR_REQ_MAGAZINE };
/* Equip / use / magazine requests from the VR hands (no native menu). MGS_VR_KEEP = none. */
void MgsVrTakeRequests(int requests[4]);
/* VR: a hand-to-hand hit on a boss (Ninja, Liquid: punch, kick, throw) does 10% more damage; the fractions
 * carry over between hits so the bonus averages out to exactly 10%. Unchanged without VR. */
int MgsVrPunchDamage(int damage);
/* Throw request from a fling while choking; valid for a few frames. */
int MgsVrTakeThrow(void);
/* A grabbable boss (Ninja, Liquid) lives: MGS_VR_VIEW_BOSS. Set by its actor, cleared when it dies. */
void MgsVrSetBoss(int boss);
int MgsVrBoss(void);
/* Fist position of the punch event (native world units). */
void MgsVrPunchPosition(int position[3]);
/* Guards that can be grabbed near Snake (centres, native units), for hand contact in VR. */
#define MGS_VR_TARGETS 4
void MgsVrSetTargets(const int *centres, int count);
int MgsVrGetTargets(int centres[MGS_VR_TARGETS * 3]);
/* Yaw towards the reaching hand while it grabs (MGS_VR_FACE_VALID). */
int MgsVrFaceDirection(int *yaw);
/* Full 3D aim ray of the right hand during first-person gameplay: direction and muzzle. */
int MgsVrAimRay(float direction[3], int position[3]);

/*
 * VR, two weapons and several items at once (beyond the original's one of each, for VR balance):
 *  - Worn items: the renderer sends the items that are on beside the equipped one (gas mask,
 *    body armour, goggles, bandana, camouflage, cigarettes, mine detector, ...). MgsVrWornMask
 *    is that mask (bit id = item id), 0 without a pose. The game's checks of "item X is on" use
 *    MgsVrItemOn (chara/snake/vr_dual.c), which also needs the item owned and allowed.
 *  - Second weapon: a firearm (SOCOM, FA-MAS / MP5, PSG1) in the hand that does not hold the
 *    native weapon fires its own rounds: the renderer counts them (its own magazine) and sends
 *    its barrel. MgsVrTakeSecondShots returns the rounds received since the last call (at most
 *    MGS_VR_SECOND_SHOTS_MAX); while MgsVrAimSecond(1) is set, MgsVrAimRay answers with the
 *    second barrel, so the game's own bullets leave from that gun.
 */
#define MGS_VR_SECOND_SHOTS_MAX 8
unsigned MgsVrWornMask(void);
int MgsVrSecondWeapon(void);
int MgsVrTakeSecondShots(void);
int MgsVrSecondAimRay(float direction[3], int position[3]);
void MgsVrAimSecond(int on);
int MgsVrItemOn(int id);

/*
 * VR grenades leave the hand along the arc the player aimed (dotted in the headset): release
 * point and velocity per game frame. 0 when no grenade arc is aimed.
 */
int MgsVrLob(int from[3], int step[3]);
/* Same gravity as bullet/tenage.c: the arc drops 16 units per frame, every frame. */
#define MGS_VR_LOB_GRAVITY 16

/*
 * VR hands touch pickups (game/item.c): while no grenade arc (MGS_VR_LOB_VALID) and no photo lens
 * (MGS_VR_LENS_RAY) is aimed, lob_from and lob_step carry the left and the right hand's touch
 * point (native world units). A hand that is not tracked is sent far outside the map (|v| > 32000).
 * MgsVrHandPoints copies the tracked ones and returns how many (0..MGS_VR_HANDS);
 * MgsVrHandTouches is 1 when one of them is within reach_xz (x and z) and reach_y (y) of position.
 */
#define MGS_VR_HANDS 2
int MgsVrHandPoints(int points[MGS_VR_HANDS * 3]);
int MgsVrHandTouches(const short position[3], int reach_xz, int reach_y);
/* Hand 0 (left) or 1 (right) is a closed fist: 1 and its touch point (native world units). */
int MgsVrFist(int hand, int point[3]);
/*
 * When a fist strikes (game/camera.c): a blow is the fist driven forward, away from the player's
 * chest, while it touches an enemy. Touch alone never strikes, so a fist that rests on him or
 * is already inside his body does nothing until it moves. reach is the distance from the chest
 * to the fist (native units, < 0 = no fist this frame), fed once per game frame.
 * Distances are per mille of the player's own standing eye height (stature, MgsVrStature), so
 * they follow the player's size, not fixed centimetres: a blow is reach grown by
 * MGS_VR_FIST_PUSH within the last MGS_VR_FIST_FRAMES frames. The same fist strikes again only
 * after it is pulled back MGS_VR_FIST_RETRACT from its furthest point (the bounce at the end of
 * a punch is shorter) and MGS_VR_FIST_GAP frames have passed.
 */
#define MGS_VR_FIST_FRAMES 10
#define MGS_VR_FIST_PUSH 80     /* 8% of the eye height: ~13 cm for a 1.60 m eye */
#define MGS_VR_FIST_RETRACT 120 /* 12%: ~19 cm */
#define MGS_VR_FIST_GAP 12      /* 0.2 s */
typedef struct MgsVrFistTrack
{
    int reach[MGS_VR_FIST_FRAMES];
    int count;    /* frames held in reach[] (the newest is reach[count - 1]) */
    int spent;    /* struck: waiting for the pull back */
    int furthest; /* furthest reach since the blow */
    int since;    /* frames since the blow */
    int pulled;   /* pulled back far enough since the blow */
} MgsVrFistTrack;
void MgsVrFistReset(MgsVrFistTrack *track);
/* 1 when this frame's fist (reach, touching an enemy) lands a blow. */
int MgsVrFistStrike(MgsVrFistTrack *track, int reach, int touching, int stature);
/*
 * One fist's frame for game/camera.c: hit follows the blows on an enemy, swing every punch
 * thrown, hit or not. MGS_VR_FIST_HIT: a blow lands now. MGS_VR_FIST_SOUND: a punch is thrown
 * now, so its swing sound plays once per punch, also in the air; a blow that lands later in the
 * same punch (the fist reached him after the swing began) stays silent.
 */
#define MGS_VR_FIST_HIT 1
#define MGS_VR_FIST_SOUND 2
int MgsVrFistStep(MgsVrFistTrack *hit, MgsVrFistTrack *swing, int reach, int touching, int stature);
/*
 * The player's standing eye height in native units, from samples of the headset's height above
 * Snake's floor while he stands (*stature starts at 0 = MGS_VR_STATURE_DEFAULT). Standing
 * samples raise it quickly; lower ones (crouching, leaning down) only drag it slowly, so it
 * settles on the usual standing height. Samples outside MGS_VR_STATURE_MIN..MAX are ignored.
 */
#define MGS_VR_STATURE_DEFAULT 1400
#define MGS_VR_STATURE_MIN 700
#define MGS_VR_STATURE_MAX 2400
int MgsVrStature(int *stature, int sample);

/*
 * Headset position in native world units (the player's real head, which may lean or walk away
 * from Snake's eye); 0 when the renderer sent none. The renderer darkens the headset when this
 * point is behind or inside the map's walls (mgs_godot_vr.c CheckHeadWall, vr_wall_blackout.gd).
 */
int MgsVrHeadPosition(int head[3]);

/* Head direction in native angle units (0..4095); 0 when no pose is available. */
int MgsVrHeadDirection(int *yaw, int *pitch);
/* Movement reference yaw in native angle units; 0 when no pose is available. */
int MgsVrMoveDirection(int *yaw);
/*
 * VR replaces "walk into a wall to press against it" with a held button:
 * returns 1 when VR is off (original behaviour) or the wall button is held.
 */
int MgsVrWallAllowed(void);
/*
 * VR launchers (Nikita, Stinger) have no native magazine: the hand loads a missile into the
 * tube. While VR is on, the launcher fires only with a loaded tube (set from the hand).
 */
void MgsVrSetLauncherLoaded(int loaded);
int MgsVrLauncherBlocked(void);
int MgsVrWallHeld(void);
/* Game pad slot (0 or 1) that receives the VR stick; 1 while ports are swapped. */
void MgsVrSetPadSlot(int slot);
int MgsVrPadSlot(void);
/*
 * Room-scale: this frame's part of the jump that brings Snake under the player's head
 * (at most 1.2 m in all, taken one run-sized step per frame); collision applies normally.
 */
int MgsVrTakeBodyShift(int *dx, int *dz);
/*
 * Enemies are solid: cuts this frame's step of Snake (x, z) so that he comes no closer than
 * MGS_VR_BODY_GAP to any body centre. Walking square into one stops him, at a slant he slides
 * along it. When an enemy has come closer by himself, Snake gets no deeper and can always leave.
 * Returns whether the step changed.
 */
#define MGS_VR_BODY_GAP 500
int MgsVrBlockStep(int step[2], const int from[2], const int (*bodies)[2], int count);
/* Analog stick bytes (PlayStation convention, 128 = centre, 0 = up/left). */
int MgsVrStickBytes(unsigned char *lx, unsigned char *ly);
/*
 * Physical lenses (MGS_VR_LENS, launcher option): the PSG1 is an ordinary standing gun and the
 * view through it lives in its scope. Latched for the session once the renderer asks for it.
 */
int MgsVrLensEnabled(void);
/* The option alone, also inside scripted scenes. */
int MgsVrLensOption(void);
/* A scripted scene runs: the original scope, camera, PSG1 and Stinger until it ends. */
void MgsVrSetScripted(int scripted);
/* The eye is at the PSG1 scope: aim ray and muzzle are the scope's line of sight. */
int MgsVrScoped(void);
#define MGS_VR_SCOPE_ZOOM 3000
/* Photo camera at the eye: where its lens is, its direction and its native zoom (320..3200). */
int MgsVrLensRay(float direction[3], int position[3], int *zoom);
/* The flying Nikita missile (the launcher's monitor): position and forward * 4096; NULL = none. */
void MgsVrSetMissile(const int position[3], const int forward[3]);
int MgsVrGetMissile(int position[3], int forward[3]);
/*
 * Effects the game starts this frame, drawn again in the headset (the original sprites exist
 * only in the flat window): position, and for bullet hits the direction back along the shot.
 */
enum { MGS_VR_FX_BLAST = 1, MGS_VR_FX_BLAST_MINI, MGS_VR_FX_BLAST_TINY, MGS_VR_FX_BLAST_HIGH, MGS_VR_FX_IMPACT };
#define MGS_VR_EFFECTS 6
typedef struct { int kind, position[3], back[3]; } MgsVrFx;
void MgsVrEffect(int kind, const short position[3], const short back[3]);
/* Moves up to MGS_VR_EFFECTS queued effects to out; returns how many. */
int MgsVrTakeEffects(MgsVrFx out[MGS_VR_EFFECTS]);
/* One-shot: the photo camera's shutter. */
int MgsVrTakeShutter(void);
/*
 * One-shot: an empty hand pulled the trigger (MGS_VR_USE). Stage traps that wait for an action
 * button (elevator call buttons) accept it, and from a little further away (libhzd/trap.c).
 * Pulled by the hand holding the PAL key (equipped), it puts the key in the terminal Snake
 * stands at or next to (s16d): that trap's enter bind runs again (libhzd/bind.c HZD_ExecVrPal).
 */
int MgsVrTakeUse(void);
/*
 * Whole-screen colour the game lays over the view this tick (okajima/stgfd_io.c: the stun
 * grenade's white flash, an additive full-screen tile). The headset lays the same colour over
 * the eyes. rgb is 0..255 each; mode is the PSX semi-transparency rate (1 = additive).
 * MgsVrGetTint returns 0 when nothing was noted in the last ticks.
 */
void MgsVrNoteTint(int r, int g, int b, int mode, int time);
int MgsVrGetTint(unsigned *rgb_mode, int time);
/*
 * Poison gas over the view this tick (takabe/gas_efct.c, e.g. the PAL terminal trap in s16d): an
 * additive colour, from its value at the middle of the view to its value at the rim. Colours are
 * r | g << 8 | b << 16. MgsVrGetGas returns 0 when nothing was noted in the last ticks; else
 * gas[0] is the middle with bit 24 set and gas[1] the rim.
 */
void MgsVrNoteGas(unsigned middle, unsigned rim, int time);
int MgsVrGetGas(unsigned gas[2], int time);
/*
 * Snowfield fog in VR (s12a-s12c, takabe/fog.c): the original fog is switched off and the
 * headset draws its own light black fog (reference.gdshader). start and width are the stage's
 * fog settings (steps of 256 depth units), sent for reference; width 0 = no fog.
 * MgsVrGetFog packs start | width << 8 | 1 << 16 (0 = none).
 */
void MgsVrSetFog(int start, int width);
unsigned MgsVrGetFog(void);
/*
 * Scrolling wall textures (takabe/tex_scrl.c): the cargo elevator fight (s14e), the tower
 * elevator (s11e) and others keep the platform still and rotate the shaft wall textures in
 * VRAM a few rows per tick, so the walls seem to rise. The headset draws prepared textures,
 * not VRAM, so the same rotation is sent and done in the shader (reference_packet.gdshaderinc).
 * owner is the scrolling actor; id is the texture (StrCode, its .p name); rows is the
 * rotating height (DG_TEX h: every row but the last). MgsVrTexScrollMove takes one tick's
 * VRAM moves (speed as tex_scrl.c, template_rows its spare rectangle). Entries go with their
 * owner. MgsVrGetTexScroll packs id | offset << 16 | rows << 24 per slot, 0 = empty.
 */
#define MGS_VR_TEX_SCROLLS 8
void MgsVrTexScrollAdd(const void *owner, int id, int rows);
void MgsVrTexScrollMove(const void *owner, int speed, int template_rows);
void MgsVrTexScrollRemove(const void *owner);
void MgsVrGetTexScroll(unsigned out[MGS_VR_TEX_SCROLLS]);
/*
 * Text the game prints next to an object in the world (game/item.c: an item's name, "FULL"),
 * noted each tick with the object's world position; the headset shows it beside the object.
 * style 0 = message rising after a pick-up, 1 = name tag with a leader line.
 */
#define MGS_VR_LABELS 4
#define MGS_VR_LABEL_TEXT 24
typedef struct { int position[3]; unsigned color, style; char text[MGS_VR_LABEL_TEXT]; } MgsVrLabel;
void MgsVrNoteLabel(const void *key, const short position[3], const char *text, int r, int g, int b, int style, int time);
int MgsVrGetLabels(MgsVrLabel out[MGS_VR_LABELS], int time);
/*
 * Mines (bullet/jirai.c claymores, scenario mines included) note where they are each game tick
 * (time = GV_Time); the headset's mine detector beeps over them. MgsVrGetMines returns the ones
 * noted in the last ticks, nearest to near[3] first, at most MGS_VR_MINES.
 */
#define MGS_VR_MINES 4
void MgsVrNoteMine(const void *key, const short position[3], int time);
int MgsVrGetMines(int positions[MGS_VR_MINES * 3], const int near[3], int time);
/*
 * Water areas (takabe/wt_area.c, wt_area2.c) note each game tick (time = GV_Time) that Snake's
 * head is under their surface, the game's own test for diving; MgsVrUnderwater is true while
 * that was noted in the last ticks.
 */
void MgsVrNoteUnderwater(int time);
int MgsVrUnderwater(int time);

/*
 * Ocelot's torture (chara/torture/torture.c) is played in Snake's eyes in VR, except the shots
 * of Ocelot (script cameras), which stay on the cinema screen. Each game tick (time = GV_Time)
 * the torture notes whether the player is in Snake's eyes, the fixed eye (native units) and
 * Snake's facing (native angle); MgsVrTortureView answers for the last ticks. The headset shows
 * life and the round's time on a floating panel: MgsVrSetTortureHud (life, its maximum, time
 * left, the round's length), read back by MgsVrGetTortureHud.
 */
void MgsVrSetTorture(const int eye[3], int yaw, int time);
/* The torture actor notes each tick that its scene runs; MgsVrTortureScene answers for the last ticks. */
void MgsVrNoteTortureScene(int time);
int MgsVrTortureScene(int time);
int MgsVrTortureView(int eye[3], int *yaw, int time);
void MgsVrSetTortureHud(int life, int life_max, int time_now, int time_max);
void MgsVrGetTortureHud(int hud[4]);
/* VR: each punch (Circle) recovers 1.5 times the original amount in the torture; unchanged without VR. */
int MgsVrTortureRecovery(int amount);

#endif
