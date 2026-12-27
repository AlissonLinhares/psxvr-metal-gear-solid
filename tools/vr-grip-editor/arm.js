// Snake's arm at a support hand, as renderers/godot/project/vr_body.gd solves it (_solve_arm,
// _elbow_pole, _swing, _ease_wrist): where the elbow goes and how far the wrist bends for a glove
// pose on a gun. A player of 1.70 m to the eyes, standing, the head level.

import * as THREE from 'three';

const V = (x, y, z) => new THREE.Vector3(x, y, z);
const RAD = Math.PI / 180, TAU = Math.PI * 2;
const clamp = (v, a, b) => Math.min(b, Math.max(a, v));
const smooth = (v) => { const x = clamp(v, 0, 1); return x * x * (3 - 2 * x); };

// Limits, read from vr_body.gd by readLimits (these are its values when this was written).
export const LIMITS = { WRIST_FLEX: 90 * RAD, WRIST_SIDE: 35 * RAD, FOREARM_TWIST: 80 * RAD, FOREARM_ROLL: 0.7, SHOULDER_GIVE: 0.07, ELBOW_SLACK: 0.004,
	MIN_UPPER_ARM: 0.66, MAX_UPPER_ARM: 1.05, MAX_ARM_STRETCH: 1.45, ELBOW_SWING: 14, ELBOW_SLIDE: 1.5, ROLL_LIMIT: 130 * RAD, GLOVE_WRIST: V(0, 0, 0.1875), WATCH_SPOT: V(0.030, 0, 0.045) };
// The body model's bones at rest (right side; the left one is its mirror) and the body that vr_body.gd
// fits to that player: metres of the model, the floor at y = 0.
const BONES = { clav: V(0.0236615, 1.4846344, -0.0130848), arm: V(0.2038309, 1.4558333, -0.0065511), fore: V(0.3823612, 1.2551438, -0.0057496), hand: V(0.5192375, 1.1244907, -0.1995025) };
const TORSO = V(0, 0, 0.125);
const BODY_SCALE = 1.0119048;
const EYES = 1.70;
const STEP = 1 / 90, FRAMES = 60;

// The gun of the game's own test (vr_body_rig_test.gd rifles()): aim (x up, y left; radians), and
// how far below the eyes it is held.
export const AIMS = [
	['reta', [0, 0]], ['para baixo e à esquerda', [-0.3, 0.6]], ['para cima e à direita', [0.4, -0.4]], ['para o chão', [-1, 0]],
];
export const HEIGHTS = [['altura do olho', 0.20], ['altura do peito', 0.50]];

export function readLimits(source) {
	for (const name in LIMITS) {
		const value = source.match(new RegExp(`const ${name} := (deg_to_rad\\()?([-\\d.]+)`));
		if (value) LIMITS[name] = parseFloat(value[2]) * (value[1] ? RAD : 1);
	}
	for (const name of ['GLOVE_WRIST', 'WATCH_SPOT']) {
		const spot = source.match(new RegExp(`const ${name} := Vector3\\(([^)]+)\\)`));
		if (spot) LIMITS[name] = V(...spot[1].split(',').map(parseFloat));
	}
}

// The gun in the player's space. A pistol is held further out than a rifle's grip.
export function gunFrame(aim, low, side, pistol) {
	const m = side === 'left' ? 1 : -1;
	const at = pistol ? V(0.04 * m, EYES + 0.05 - low, -0.44) : V(0.10 * m, EYES - low, -0.28);
	return new THREE.Matrix4().makeRotationFromEuler(new THREE.Euler(aim[0], aim[1] * m, 0, 'YXZ')).setPosition(at);
}

const slide = (v, along) => v.clone().addScaledVector(along, -v.dot(along));
const signedAngle = (a, b, axis) => { const c = a.clone().cross(b); return Math.atan2(c.length(), a.dot(b)) * (c.dot(axis) < 0 ? -1 : 1); };
const turned = (v, axis, angle) => v.clone().applyAxisAngle(axis, angle);
function slerp(a, b, t) {
	const angle = a.angleTo(b), axis = a.clone().cross(b);
	return axis.lengthSq() < 1e-12 ? a.clone().lerp(b, t) : a.clone().applyAxisAngle(axis.normalize(), angle * t);
}
function bend(start, target, upper, lower, pole) {
	const way = target.clone().sub(start), along = way.clone().normalize();
	const length = clamp(way.length(), Math.abs(upper - lower) + 0.01, (upper + lower) * 0.9995);
	const out = slide(pole, along).normalize();
	const x = (upper * upper - lower * lower + length * length) / (2 * length);
	return { elbow: start.clone().addScaledVector(along, x).addScaledVector(out, Math.sqrt(Math.max(upper * upper - x * x, 0))), out };
}
function basis(along, side) {
	const y = along.clone().normalize(), z = slide(side, y).normalize();
	return new THREE.Matrix4().makeBasis(y.clone().cross(z), y, z);
}
// x = towards the palm or the back of the hand, y = towards the thumb or the little finger (radians).
export const wristBend = (back) => [Math.atan2(back.x, back.z), Math.asin(clamp(back.y, -1, 1))];
const strainOf = (back) => { const [x, y] = wristBend(back); return Math.hypot(x / LIMITS.WRIST_FLEX, y / LIMITS.WRIST_SIDE); };
function wristLimit(back) {
	let [x, y] = wristBend(back);
	const over = Math.hypot(x / LIMITS.WRIST_FLEX, y / LIMITS.WRIST_SIDE);
	if (over <= 1) return back;
	x /= over; y /= over;
	return V(Math.sin(x) * Math.cos(y), Math.sin(y), Math.cos(x) * Math.cos(y));
}
function elbowWrong(offset, way, outward) {
	const aside = slide(offset, way.clone().normalize());
	return Math.max(aside.y, -aside.dot(outward), 0);
}

// The watch's axes from a hand's: X towards the fingers, Y out of the palm, Z away from the thumb.
function watchOn(hand) {
	const x = V(0, 0, 0), y = V(0, 0, 0), z = V(0, 0, 0);
	hand.extractBasis(x, y, z);
	return new THREE.Matrix4().makeBasis(z.negate(), x, y.negate());
}
// Where the watch is on a hand whose wrist is straight (poses that say nothing about the arm).
export function watchBehind(glove) {
	return watchOn(new THREE.Matrix4().extractRotation(glove)).setPosition(LIMITS.GLOVE_WRIST.clone().add(LIMITS.WATCH_SPOT).applyMatrix4(glove));
}

// `glove`: the visible hand (the glove node turned by its wrist bone, vr_hand.gd visible_frame) in the
// player's space. Returns the elbow and wrist there, the wrist's bend in degrees, strain (1 = the
// limits), the hand's twist against the sleeve in degrees and `watch`, the watch's place on that
// sleeve (vr_body.gd watch_frame; the game wears it on the left one only).
export function solveArm(side, glove) {
	const L = LIMITS, sign = side === 'right' ? 1 : -1;
	const rest = {};
	for (const name in BONES) rest[name] = V(BONES[name].x * sign, BONES[name].y, BONES[name].z);
	const hand = new THREE.Quaternion().setFromRotationMatrix(new THREE.Matrix4().extractRotation(glove)), into = hand.clone().invert();
	const wrist = L.GLOVE_WRIST.clone().applyMatrix4(glove).divideScalar(BODY_SCALE);
	const local = (v) => v.clone().applyQuaternion(into), world = (v) => v.clone().applyQuaternion(hand);
	const outward = V(sign, 0, 0), handUp = world(V(0, 1, 0)), handSide = world(V(1, 0, 0));
	let upper = rest.arm.distanceTo(rest.fore), lower = rest.fore.distanceTo(rest.hand);
	const start = rest.arm.clone().add(TORSO), way = wrist.clone().sub(start);
	const pull = smooth((way.length() / (upper + lower) - 0.80) / 0.25);
	const shoulder = start.clone().addScaledVector(way.clone().normalize(), 0.045 * pull);
	shoulder.y += 0.035 * smooth((wrist.y - start.y) / 0.35);
	const stretch = clamp(shoulder.distanceTo(wrist) / ((upper + lower) * 0.995), 1, L.MAX_ARM_STRETCH);
	upper *= stretch; lower *= stretch;
	const along = wrist.clone().sub(shoulder).normalize(), length = wrist.distanceTo(shoulder);

	const shoulderFor = (elbow) => { const reach = elbow.clone().sub(shoulder), l = reach.length(); return shoulder.clone().addScaledVector(reach.normalize(), clamp(l - upper, -L.SHOULDER_GIVE, L.SHOULDER_GIVE)); };
	const upperArm = (elbow) => elbow.distanceTo(shoulderFor(elbow));
	const fits = (elbow) => {
		const at = elbow.clone().sub(TORSO);
		if (at.y < 1.44 && Math.abs(at.z) < 0.12 && at.x * sign < 0.18) return false;
		const from = shoulderFor(elbow);
		return elbow.distanceTo(from) > upper * L.MIN_UPPER_ARM && elbowWrong(elbow.clone().sub(from), wrist.clone().sub(from), outward) <= L.ELBOW_SLACK;
	};
	const elbowAt = (back) => wrist.clone().addScaledVector(back, lower);
	const limited = (elbow) => elbowAt(world(wristLimit(local(elbow.clone().sub(wrist).normalize()))));

	const ease = V(0.40 * sign, -1, 0.30).normalize();
	const first = along.clone().cross(ease).normalize().cross(along);
	const cost = (pole, last) => {
		const elbow = bend(shoulder, wrist, upper, lower, pole).elbow;
		const back = elbow.clone().sub(wrist).normalize();
		const strain = strainOf(local(back));
		let sum = strain * strain + 6 * Math.max(strain - 0.9, 0);
		const thumb = slide(handUp, back);
		const twist = thumb.lengthSq() > 1e-4 ? Math.abs(signedAngle(pole.clone().negate(), thumb, back)) : 0;
		sum += 0.25 * twist * twist + 4 * Math.max(twist - L.FOREARM_TWIST, 0) + 0.7 * (1 - pole.dot(ease));
		if (last) sum += 0.35 * (1 - pole.dot(last));
		const wrong = elbowWrong(pole, along, outward);
		if (wrong > 0) sum += 4 + 60 * wrong;
		sum += 12 * Math.max(-pole.z - 0.10, 0) * smooth(-along.y * 2);
		const at = elbow.clone().sub(TORSO);
		if (at.y < 1.46 && Math.abs(at.z) < 0.16) sum += 40 * Math.max(0.225 - at.x * sign, 0);
		return sum + 60 * Math.max(0.055 - elbow.y, 0);
	};
	const poleFor = (last) => {
		let best = Infinity, angle = 0, step = TAU / 16;
		for (let attempt = 0; attempt < 22; attempt++) {
			let turn = step * attempt;
			if (attempt >= 16) {
				if (attempt % 2 === 0) step *= 0.5;
				turn = angle + (attempt % 2 === 0 ? step : -step);
			}
			const value = cost(turned(first, along, turn), last);
			if (value < best) { best = value; angle = turn; }
		}
		let pole = turned(first, along, angle);
		if (last && last.dot(pole) > -0.99) {
			let slow = slerp(last, pole, 1 - Math.exp(-25 * STEP)).normalize();
			for (let attempt = 0; attempt < 6 && elbowWrong(slow, along, outward) > 0.02; attempt++) slow = slerp(slow, pole, 0.5).normalize();
			pole = slow;
		}
		return pole;
	};
	const easeWrist = (back) => {
		let least = strainOf(local(back)), step = 0.32;
		const longest = Math.max(upperArm(elbowAt(back)), upper * L.MAX_UPPER_ARM);
		for (let attempt = 0; attempt < 14; attempt++) {
			if (least <= 1 || step < 0.008) break;
			const across = back.clone().cross(Math.abs(back.dot(handUp)) < 0.9 ? handUp : handSide).normalize();
			let best = back;
			for (let spoke = 0; spoke < 8; spoke++) {
				const next = turned(back, back.clone().cross(turned(across, back, TAU * spoke / 8)).normalize(), step);
				const strain = strainOf(local(next));
				if (strain < least && upperArm(elbowAt(next)) <= longest && fits(elbowAt(next))) { least = strain; best = next; }
			}
			if (best === back) step *= 0.5;
			back = best;
		}
		return back;
	};

	let last = null, swing = null, elbow = null;
	for (let frame = 0; frame < FRAMES; frame++) {
		last = poleFor(last);
		const solved = bend(shoulder, wrist, upper, lower, last);
		elbow = limited(solved.elbow);
		for (let attempt = 0; attempt < 4; attempt++) {
			const at = elbow.clone().sub(TORSO);
			if (at.y > 1.46 || Math.abs(at.z) > 0.13 || at.x * sign > 0.19) break;
			at.x = 0.30 * sign;
			elbow = limited(at.add(TORSO));
		}
		if (!fits(elbow)) {
			const wanted = elbow.clone().sub(wrist).normalize(), sound = solved.elbow.clone().sub(wrist).normalize();
			let from = 0, to = 1;
			for (let attempt = 0; attempt < 7; attempt++) {
				const part = (from + to) / 2;
				if (fits(elbowAt(slerp(wanted, sound, part)))) to = part; else from = part;
			}
			elbow = elbowAt(easeWrist(slerp(wanted, sound, to)));
		}
		// It swings there, at an arm's speed.
		let out = slide(solved.out.clone().multiplyScalar(0.03).add(elbow).sub(shoulder), along).normalize();
		let reach = elbow.distanceTo(shoulder);
		if (swing) {
			let turn = signedAngle(swing.out, out, along);
			if (Math.abs(turn) > 1.5 && elbowWrong(turned(swing.out, along, turn / 2), along, outward) > elbowWrong(turned(swing.out, along, turn / 2 + Math.PI), along, outward)) turn -= TAU * Math.sign(turn);
			out = turned(swing.out, along, clamp(turn, -L.ELBOW_SWING * STEP, L.ELBOW_SWING * STEP));
			reach = swing.reach + clamp(reach - swing.reach, -L.ELBOW_SLIDE * STEP, L.ELBOW_SLIDE * STEP);
		}
		reach = clamp(reach, Math.abs(length - lower), length + lower);
		swing = { out, reach };
		const x = (reach * reach - lower * lower + length * length) / (2 * length);
		elbow = shoulder.clone().addScaledVector(along, x).addScaledVector(out, Math.sqrt(Math.max(reach * reach - x * x, 0)));
	}
	const back = elbow.clone().sub(wrist).normalize(), [flex, aside] = wristBend(local(back));

	// The hand's roll about the forearm; the sleeve takes FOREARM_ROLL of it.
	const hinge = along.clone().cross(swing.out), fore = wrist.clone().sub(elbow), foreRest = rest.hand.clone().sub(rest.fore);
	const foreTurn = basis(fore, hinge.clone().cross(fore)).multiply(basis(foreRest, rest.fore.clone().sub(rest.arm.clone().add(rest.hand).multiplyScalar(0.5))).transpose());
	const z = foreRest.clone().negate().normalize(), y = slide(V(-0.24 * sign, 0.28, -0.31), z).normalize();
	const handTurn = new THREE.Matrix4().makeRotationFromQuaternion(hand).multiply(new THREE.Matrix4().makeBasis(y.clone().cross(z), y, z).transpose());
	const q = new THREE.Quaternion().setFromRotationMatrix(foreTurn.clone().transpose().multiply(handTurn));
	const wrap = (a) => a - TAU * Math.floor((a + Math.PI) / TAU);
	const roll = wrap(2 * Math.atan2(V(q.x, q.y, q.z).dot(foreRest.normalize()), q.w));
	const twist = wrap(roll - clamp(roll, -L.ROLL_LIMIT, L.ROLL_LIMIT) * L.FOREARM_ROLL);
	// The sleeve: the forearm's turn with its part of the roll, about the elbow, in the body's size.
	const hold = new THREE.Matrix4().makeBasis(y.clone().cross(z), y, z);
	const place = watchOn(hold).setPosition(rest.hand.clone().add(L.WATCH_SPOT.clone().applyMatrix4(hold)));
	const watch = foreTurn.multiply(new THREE.Matrix4().makeRotationAxis(foreRest, clamp(roll, -L.ROLL_LIMIT, L.ROLL_LIMIT) * L.FOREARM_ROLL))
		.setPosition(elbow.clone()).scale(V(stretch, stretch, stretch)).multiply(new THREE.Matrix4().makeTranslation(rest.fore.clone().negate())).multiply(place)
		.premultiply(new THREE.Matrix4().makeScale(BODY_SCALE, BODY_SCALE, BODY_SCALE));
	return { watch, elbow: elbow.multiplyScalar(BODY_SCALE), wrist: wrist.multiplyScalar(BODY_SCALE), flex: flex / RAD, side: aside / RAD,
		strain: Math.hypot(flex / L.WRIST_FLEX, aside / L.WRIST_SIDE), twist: twist / RAD, roll: roll / RAD };
}
