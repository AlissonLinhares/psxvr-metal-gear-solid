// VR grip editor: places the gloves on every VR weapon / item and poses their fingers, with
// a vertex-level clipping check. Reads and writes renderers/godot/project/vr_grips.json
// through server.py; the game reloads that file while it runs.
//
// Frames match the game (vr_hand.gd, vr_firearm.gd, vr_inventory.gd, vr_ordnance.gd):
//  - the object (gun, item) sits at the origin in its own frame (metres, Godot axes);
//  - each pose is the glove's hand node in that frame; the glove model sits at hand_offset;
//  - fingers are the glove bones' local rotations (same values Godot's Skeleton3D takes);
//  - weapons: "aim" is the controller aim pose in the gun frame (nxr grab point). Items and
//    ordnance: the hand stays at its rest on the controller and the object follows the hand.
import * as THREE from 'three';
import { GLTFLoader } from 'three/addons/loaders/GLTFLoader.js';
import { OrbitControls } from 'three/addons/controls/OrbitControls.js';
import { TransformControls } from 'three/addons/controls/TransformControls.js';
import { computeBoundsTree, acceleratedRaycast } from 'three-mesh-bvh';

THREE.BufferGeometry.prototype.computeBoundsTree = computeBoundsTree;
THREE.Mesh.prototype.raycast = acceleratedRaycast;

const $ = (id) => document.getElementById(id);
const DEG = Math.PI / 180;
const CLIP = 0.0015;        // penetration that counts as clipping (m)
const TOUCH = 0.004;        // a finger vertex this close to the surface touches it (m)
const FINGERS = {
	Thumb: ['Thumb_Metacarpal', 'Thumb_Proximal', 'Thumb_Distal', 'Thumb_Tip'],
	Index: ['Index_Metacarpal', 'Index_Proximal', 'Index_Intermediate', 'Index_Distal', 'Index_Tip'],
	Middle: ['Middle_Metacarpal', 'Middle_Proximal', 'Middle_Intermediate', 'Middle_Distal', 'Middle_Tip'],
	Ring: ['Ring_Metacarpal', 'Ring_Proximal', 'Ring_Intermediate', 'Ring_Distal', 'Ring_Tip'],
	Little: ['Little_Metacarpal', 'Little_Proximal', 'Little_Intermediate', 'Little_Distal', 'Little_Tip'],
};
const FINGER_NAMES = { Thumb: 'Polegar', Index: 'Indicador', Middle: 'Médio', Ring: 'Anelar', Little: 'Mínimo' };
const JOINT_NAMES = { Metacarpal: 'base', Proximal: '1ª', Intermediate: '2ª', Distal: '3ª' };
// Joints the automatic fit closes, in order (the four finger metacarpals stay as they are).
const FIT_JOINTS = {
	Thumb: ['Thumb_Metacarpal', 'Thumb_Proximal', 'Thumb_Distal'],
	Index: ['Index_Proximal', 'Index_Intermediate', 'Index_Distal'],
	Middle: ['Middle_Proximal', 'Middle_Intermediate', 'Middle_Distal'],
	Ring: ['Ring_Proximal', 'Ring_Intermediate', 'Ring_Distal'],
	Little: ['Little_Proximal', 'Little_Intermediate', 'Little_Distal'],
};
const PALM_BONES = ['Wrist', 'Palm', 'Index_Metacarpal', 'Middle_Metacarpal', 'Ring_Metacarpal', 'Little_Metacarpal'];
const POSE_NAMES = { primary: 'Empunhadura', trigger: 'Gatilho puxado', secondary: 'Mão de apoio', slide: 'Ferrolho', magazine: 'Carregador',
	right: 'Mão direita', left: 'Mão esquerda', pin: 'Pino', remote: 'Detonador' };
const AXES = { '+X': [1, 0, 0], '-X': [-1, 0, 0], '+Y': [0, 1, 0], '-Y': [0, -1, 0], '+Z': [0, 0, 1], '-Z': [0, 0, -1] };

let data = null;
let handPoses = null;
let triggerSettings = {};      // grip key ("weapon/socom") -> {angle (deg), offset, travel (m)} from vr_guns.gd
let current = { key: null, pose: null };
let dirty = false;
const undoStack = [];
const models = new Map();       // model path -> {root, meshes}
const gloves = {};              // side -> glove
const ghosts = {};              // side -> ghost glove (where the real hand is)
let objectRoot = null;
let colliders = [];             // [{mesh, geometry}] world-space BVH copies of the visible parts
let markers = new THREE.Group();
let clipPoints = null;
const fingerState = {};         // side -> bone -> {base: Quaternion, flex, splay, twist}

// ---------------------------------------------------------------- scene

const view = $('view');
const renderer = new THREE.WebGLRenderer({ antialias: true });
renderer.setPixelRatio(window.devicePixelRatio);
view.appendChild(renderer.domElement);
const scene = new THREE.Scene();
scene.background = new THREE.Color(0x14171a);
const camera = new THREE.PerspectiveCamera(40, 1, 0.005, 20);
camera.position.set(0.45, 0.25, 0.55);
const orbit = new OrbitControls(camera, renderer.domElement);
orbit.target.set(0, 0, 0);
orbit.enableDamping = true;
scene.add(new THREE.HemisphereLight(0xdfe8ff, 0x303030, 1.6));
const sun = new THREE.DirectionalLight(0xffffff, 1.6);
sun.position.set(1, 2, 1.5);
scene.add(sun);
const fill = new THREE.DirectionalLight(0xffffff, 0.6);
fill.position.set(-1.5, -0.5, -1);
scene.add(fill);
const grid = new THREE.GridHelper(1, 20, 0x3a4148, 0x262b30);
grid.position.y = -0.25;
scene.add(grid);
scene.add(new THREE.AxesHelper(0.05));
scene.add(markers);

const gizmo = new TransformControls(camera, renderer.domElement);
gizmo.setSpace('local');
gizmo.setSize(0.7);
scene.add(gizmo.getHelper());
gizmo.addEventListener('dragging-changed', (event) => {
	orbit.enabled = !event.value;
	if (event.value) pushUndo();
	else { refreshNumbers(); }
});
gizmo.addEventListener('objectChange', () => { storeGizmoTarget(); refreshNumbers(false); });

const controllerMarker = makeControllerMarker();
scene.add(controllerMarker);

function resize() {
	const width = view.clientWidth, height = view.clientHeight;
	renderer.setSize(width, height);
	camera.aspect = width / height;
	camera.updateProjectionMatrix();
}
window.addEventListener('resize', resize);

// Four-side view: right, left, front and top cameras around the object and hand.
let quad = false;
let quadOnHand = true;
const quadCameras = [0, 1, 2, 3].map(() => new THREE.PerspectiveCamera(30, 1, 0.005, 20));
const QUAD_VIEWS = [['Direita', [1, 0.15, 0.1]], ['Esquerda', [-1, 0.15, 0.1]], ['Frente', [0.15, 0.2, -1]], ['Cima', [0.1, 1, 0.35]]];

function placeQuadCameras() {
	const box = new THREE.Box3();
	if (quadOnHand && pose()) { skin(gloves[pose().hand]); box.setFromPoints(gloves[pose().hand].positions).expandByScalar(0.015); }
	else {
		for (const collider of colliders) box.union(collider.geometry.boundingBox);
		if (pose()) box.expandByObject(gloves[pose().hand].node);
	}
	const centre = box.getCenter(new THREE.Vector3());
	const radius = box.getSize(new THREE.Vector3()).length() / 2;
	for (const [index, camera] of quadCameras.entries()) {
		const direction = new THREE.Vector3(...QUAD_VIEWS[index][1]).normalize();
		camera.position.copy(centre).addScaledVector(direction, radius / Math.tan(15 * DEG) * 0.85);
		camera.up.set(0, 1, 0);
		if (Math.abs(direction.y) > 0.9) camera.up.set(0, 0, -1);
		camera.lookAt(centre);
	}
}

function setQuad(value) {
	quad = value;
	document.body.classList.toggle('quad', quad);
	$('quad').classList.toggle('on', quad);
	$('labels').style.display = quad ? '' : 'none';
	resize();
	if (quad) placeQuadCameras();
}

// Fly the camera with WASD (Q down, E up, Shift faster), like a game editor.
const FLY_KEYS = new Set(['KeyW', 'KeyA', 'KeyS', 'KeyD', 'KeyQ', 'KeyE', 'ShiftLeft', 'ShiftRight']);
const held = new Set();
let lastFrame = performance.now();

function fly(delta) {
	if (!held.size) return;
	const speed = (held.has('ShiftLeft') || held.has('ShiftRight') ? 1.2 : 0.35) * delta;
	const forward = new THREE.Vector3();
	camera.getWorldDirection(forward);
	const right = new THREE.Vector3().crossVectors(forward, camera.up).normalize();
	const move = new THREE.Vector3();
	if (held.has('KeyW')) move.add(forward);
	if (held.has('KeyS')) move.sub(forward);
	if (held.has('KeyD')) move.add(right);
	if (held.has('KeyA')) move.sub(right);
	if (held.has('KeyE')) move.y += 1;
	if (held.has('KeyQ')) move.y -= 1;
	if (move.lengthSq() === 0) return;
	move.normalize().multiplyScalar(speed);
	camera.position.add(move);
	orbit.target.add(move);
}

function frame() {
	const now = performance.now();
	fly(Math.min((now - lastFrame) / 1000, 0.1));
	lastFrame = now;
	orbit.update();
	if (quad) {
		const width = view.clientWidth, height = view.clientHeight;
		renderer.setScissorTest(true);
		for (const [index, cam] of quadCameras.entries()) {
			const x = (index % 2) * width / 2, y = (index < 2 ? 1 : 0) * height / 2;
			renderer.setViewport(x, y, width / 2, height / 2);
			renderer.setScissor(x, y, width / 2, height / 2);
			cam.aspect = width / height;
			cam.updateProjectionMatrix();
			gizmo.getHelper().visible = false;
			renderer.render(scene, cam);
		}
		gizmo.getHelper().visible = true;
		renderer.setScissorTest(false);
		renderer.setViewport(0, 0, width, height);
	} else {
		renderer.render(scene, camera);
	}
	requestAnimationFrame(frame);
}

function makeControllerMarker() {
	const group = new THREE.Group();
	const material = new THREE.MeshStandardMaterial({ color: 0x4d6b8a, transparent: true, opacity: 0.35, depthWrite: false });
	// Rough controller body behind / under the aim pose origin.
	const body = new THREE.Mesh(new THREE.CylinderGeometry(0.018, 0.022, 0.11, 16), material);
	body.rotation.x = Math.PI / 2 - 0.5;
	body.position.set(0, -0.045, 0.06);
	group.add(body);
	const ray = new THREE.Line(new THREE.BufferGeometry().setFromPoints([new THREE.Vector3(), new THREE.Vector3(0, 0, -0.8)]),
		new THREE.LineDashedMaterial({ color: 0x7fb0ff, dashSize: 0.02, gapSize: 0.01 }));
	ray.computeLineDistances();
	group.add(ray);
	group.add(new THREE.AxesHelper(0.03));
	return group;
}

// ---------------------------------------------------------------- math helpers

const toMatrix = (t) => new THREE.Matrix4().compose(new THREE.Vector3(...t.p), new THREE.Quaternion(...t.q).normalize(), new THREE.Vector3(1, 1, 1));
function fromMatrix(matrix) {
	const p = new THREE.Vector3(), q = new THREE.Quaternion(), s = new THREE.Vector3();
	matrix.decompose(p, q, s);
	return { p: [p.x, p.y, p.z].map(round6), q: [q.x, q.y, q.z, q.w].map(round6) };
}
const round6 = (v) => Math.round(v * 1e6) / 1e6;
const quat = (array) => new THREE.Quaternion(...array).normalize();
const qArray = (q) => [q.x, q.y, q.z, q.w].map(round6);
const mirrorQ = (array) => [array[0], -array[1], -array[2], array[3]];
const suffix = (side) => (side === 'left' ? '_L' : '_R');

// ---------------------------------------------------------------- loading

const loader = new GLTFLoader();
const loadGltf = (url) => new Promise((resolve, reject) => loader.load(url, resolve, undefined, reject));

async function loadGlove(side, ghost) {
	const gltf = await loadGltf(`/res/vr_hand_${side}.gltf`);
	const root = gltf.scene;
	root.position.fromArray(data.hand_offset);
	const node = new THREE.Group();
	node.add(root);
	let mesh = null;
	root.traverse((child) => { if (child.isSkinnedMesh) mesh = child; });
	const material = ghost
		? new THREE.MeshBasicMaterial({ color: 0x7fb0ff, wireframe: true, transparent: true, opacity: 0.18, depthWrite: false })
		: new THREE.MeshStandardMaterial({ color: 0xc9a27e, roughness: 0.75, transparent: true, opacity: 1.0 });
	mesh.material = material;
	mesh.frustumCulled = false;
	const bones = {};
	for (const bone of mesh.skeleton.bones) bones[bone.name.slice(0, -2)] = bone;
	const rest = {};
	for (const name in bones) rest[name] = bones[name].quaternion.clone();
	scene.add(node);
	const glove = { side, node, mesh, bones, rest, material };
	if (!ghost) prepareGloveGeometry(glove);
	return glove;
}

// Per vertex: which bone moves it most (finger / palm grouping for the clipping checks).
function prepareGloveGeometry(glove) {
	const geometry = glove.mesh.geometry;
	const skinIndex = geometry.attributes.skinIndex, skinWeight = geometry.attributes.skinWeight;
	const names = glove.mesh.skeleton.bones.map((bone) => bone.name.slice(0, -2));
	glove.dominant = new Array(skinIndex.count);
	for (let i = 0; i < skinIndex.count; i++) {
		let best = 0, weight = -1;
		for (let k = 0; k < 4; k++) {
			const w = skinWeight.getComponent(i, k);
			if (w > weight) { weight = w; best = skinIndex.getComponent(i, k); }
		}
		glove.dominant[i] = names[best];
	}
	// A working copy of the skinned surface for the reverse test (object points inside the glove).
	glove.surface = new THREE.BufferGeometry();
	glove.surface.setAttribute('position', new THREE.BufferAttribute(new Float32Array(skinIndex.count * 3), 3));
	glove.surface.setIndex(geometry.index.clone());
	glove.positions = new Array(skinIndex.count).fill(null).map(() => new THREE.Vector3());
	// Curl axes from the open -> closed poses (vr_hand_*_open/closed.res).
	glove.axes = {};
	for (const name in handPoses[glove.side].open) {
		const open = quat(handPoses[glove.side].open[name]);
		const closed = quat(handPoses[glove.side].closed[name]);
		const delta = open.clone().invert().multiply(closed);
		let flex = new THREE.Vector3(delta.x, delta.y, delta.z);
		const angle = 2 * Math.acos(Math.min(1, Math.abs(delta.w)));
		if (flex.lengthSq() < 1e-10) flex.set(1, 0, 0);
		flex.normalize();
		if (delta.w < 0) flex.negate();
		const bone = glove.bones[name];
		const along = bone.children.length ? bone.children[0].position.clone().normalize() : new THREE.Vector3(0, 1, 0);
		const splay = new THREE.Vector3().crossVectors(along, flex).normalize();
		glove.axes[name] = { open, closed, flex, splay, twist: along, range: angle };
	}
}

async function loadModel(entry) {
	if (models.has(entry.model)) return models.get(entry.model);
	const gltf = await loadGltf('/res/' + entry.model);
	const root = gltf.scene;
	const albedo = await new Promise((resolve) => new THREE.TextureLoader().load('/res/' + entry.model.replace(/\.glb$/, '_albedo.png'), resolve, undefined, () => resolve(null)));
	if (albedo) {
		albedo.flipY = false;
		albedo.colorSpace = THREE.SRGBColorSpace;
		albedo.magFilter = THREE.NearestFilter;
		albedo.minFilter = THREE.NearestFilter;
	}
	const meshes = [];
	root.traverse((child) => {
		if (!child.isMesh) return;
		child.material = new THREE.MeshStandardMaterial({ map: albedo, color: albedo ? 0xffffff : 0x888888, roughness: 0.6, metalness: 0.2 });
		meshes.push(child);
	});
	// The trigger part and its rest, so the trigger pose can show it at the end of its travel.
	const trigger = root.getObjectByName('Trigger') || null;
	const model = { root, meshes, trigger, triggerRest: trigger ? trigger.quaternion.clone() : null, triggerRestPosition: trigger ? trigger.position.clone() : null };
	models.set(entry.model, model);
	return model;
}

// ---------------------------------------------------------------- entries

function entry() { return data.grips[current.key]; }
function pose() { return entry().poses[current.pose]; }

function buildList() {
	const groups = { weapon: 'Armas', ordnance: 'Granadas e explosivos', item: 'Itens' };
	const list = $('list');
	list.innerHTML = '';
	for (const kind in groups) {
		const header = document.createElement('div');
		header.className = 'group';
		header.textContent = groups[kind];
		list.appendChild(header);
		for (const key in data.grips) {
			const grip = data.grips[key];
			if (grip.kind !== kind) continue;
			const button = document.createElement('button');
			button.dataset.key = key;
			button.innerHTML = `${grip.label}<span class="mark"></span>`;
			button.onclick = () => select(key);
			list.appendChild(button);
		}
	}
}

async function select(key, poseName = null) {
	current.key = key;
	const grip = entry();
	current.pose = poseName && grip.poses[poseName] ? poseName : Object.keys(grip.poses)[0];
	for (const button of document.querySelectorAll('#list button')) button.classList.toggle('active', button.dataset.key === key);
	$('title').textContent = grip.label;
	if (objectRoot) scene.remove(objectRoot);
	const model = await loadModel(grip);
	objectRoot = model.root;
	objectRoot.matrixAutoUpdate = true;
	const xform = grip.model_xform ? toMatrix(grip.model_xform) : new THREE.Matrix4();
	xform.decompose(objectRoot.position, objectRoot.quaternion, objectRoot.scale);
	objectRoot.scale.multiplyScalar(grip.scale ?? 1);
	scene.add(objectRoot);
	$('scale-row').style.display = grip.kind === 'weapon' ? '' : 'none';
	$('scale').value = ((grip.scale ?? 1) * 100).toFixed(1);
	buildPoseTabs();
	await selectPose(current.pose);
}

function buildPoseTabs() {
	const box = $('poses');
	box.innerHTML = '';
	for (const name in entry().poses) {
		const button = document.createElement('button');
		button.className = 'tool' + (name === current.pose ? ' on' : '');
		button.textContent = POSE_NAMES[name] || name;
		button.onclick = () => selectPose(name);
		box.appendChild(button);
	}
}

async function selectPose(name) {
	current.pose = name;
	for (const [index, button] of [...$('poses').children].entries()) button.classList.toggle('on', Object.keys(entry().poses)[index] === name);
	const grip = entry(), active = pose();
	// Parts shown (and collided with) for this pose: a magazine pose only has the magazine.
	const hidden = new Set(grip.hidden || []);
	const parts = active.parts ? new Set(active.parts) : null;
	for (const mesh of models.get(grip.model).meshes) {
		mesh.visible = !hidden.has(mesh.name) && (!parts || parts.has(mesh.name));
	}
	placeTrigger(grip, name === 'trigger' ? 1 : 0);
	scene.updateMatrixWorld(true);
	buildColliders();
	// Active glove and, for weapons, the other hand on its main pose for reference.
	for (const side of ['right', 'left']) {
		gloves[side].node.visible = false;
		ghosts[side].node.visible = false;
	}
	applyPose(gloves[active.hand], active);
	gloves[active.hand].node.visible = true;
	gloves[active.hand].material.opacity = 1.0;
	const other = otherPose();
	if (other && $('show-other').checked) {
		applyPose(gloves[other.hand], other);
		gloves[other.hand].node.visible = true;
		gloves[other.hand].material.opacity = 0.45;
	}
	loadFingerState(active.hand, active);
	buildFingerPanel();
	attachGizmo();
	updateMarkers();
	refreshNumbers();
	showClip(null);
	$('place-row').style.display = grip.kind === 'weapon' && current.pose !== 'magazine' ? 'none' : '';
	$('mirror').style.display = grip.poses.right && grip.poses.left && (name === 'right' || name === 'left') ? '' : 'none';
	$('mirror').textContent = name === 'left' ? 'Copiar da mão direita' : 'Copiar da mão esquerda';
	$('hud').textContent = `${grip.label} · ${POSE_NAMES[name] || name} · mão ${active.hand === 'right' ? 'direita' : 'esquerda'}`;
	updateMarksInList();
	if (quad) placeQuadCameras();
}

// Trigger part at `pull` (0..1) of its travel, as vr_guns.gd / vr_firearm.gd place it: rest moved
// by trigger_offset along the gun's Z, turned about the gun's X axis by -pull * trigger_angle
// (around the part's origin) and slid back by pull * trigger_travel.
function placeTrigger(grip, pull) {
	const model = models.get(grip.model);
	if (!model || !model.trigger) return;
	const part = model.trigger;
	part.quaternion.copy(model.triggerRest);
	part.position.copy(model.triggerRestPosition);
	if (grip.kind !== 'weapon') return;
	const settings = triggerSettings[current.key] || {};
	scene.updateMatrixWorld(true);
	const toParent = part.parent ? new THREE.Matrix3().setFromMatrix4(part.parent.matrixWorld).invert() : new THREE.Matrix3();
	// One metre of the gun's Z in the parent frame (the gun is scaled around its origin, its offsets too).
	const back = new THREE.Vector3(0, 0, 1).applyMatrix3(toParent).multiplyScalar(grip.scale ?? 1);
	part.position.addScaledVector(back, (settings.offset ?? 0) + pull * (settings.travel ?? 0));
	if (pull <= 0) return;
	const axis = new THREE.Vector3(1, 0, 0).applyMatrix3(toParent).normalize();
	part.quaternion.premultiply(new THREE.Quaternion().setFromAxisAngle(axis, -pull * (settings.angle ?? 14) * DEG));
}

// trigger_angle / trigger_offset / trigger_travel of each gun from vr_guns.gd (the game's
// source), keyed by its "grips" entry.
async function loadTriggerAngles() {
	try {
		const source = await fetch('/res/vr_guns.gd').then((r) => (r.ok ? r.text() : ''));
		const chunks = source.split('"grips": "').slice(1);
		for (const chunk of chunks) {
			const key = chunk.slice(0, chunk.indexOf('"'));
			if (!key || key in triggerSettings) continue;
			const value = (name) => { const match = chunk.match(new RegExp(`"trigger_${name}":\\s*(-?[\\d.]+)`)); return match ? parseFloat(match[1]) : undefined; };
			triggerSettings[key] = { angle: value('angle'), offset: value('offset'), travel: value('travel') };
		}
	} catch (error) {
		console.warn('vr_guns.gd: trigger angles not read', error);
	}
}

function otherPose() {
	const grip = entry(), active = pose();
	if (grip.kind === 'weapon') {
		if (active.hand === 'left') return grip.poses.primary;
		return grip.poses.secondary && grip.two_handed !== false ? grip.poses.secondary : null;
	}
	if (grip.kind === 'ordnance' && active.hand === 'left') return grip.poses.right;
	return null;
}

function applyPose(glove, p) {
	toMatrix(p).decompose(glove.node.position, glove.node.quaternion, glove.node.scale);
	for (const name in glove.bones) glove.bones[name].quaternion.copy(glove.rest[name]);
	for (const name in p.fingers || {}) if (glove.bones[name]) glove.bones[name].quaternion.copy(quat(p.fingers[name]));
	glove.node.updateMatrixWorld(true);
}

// Where the real hand / controller is: weapons follow the aim pose, items follow the hand.
function controllerMatrix() {
	const grip = entry(), active = pose();
	const rest = toMatrix(data.rest[active.hand]);
	if (grip.kind === 'weapon' && (current.pose === 'primary' || current.pose === 'trigger')) return toMatrix(grip.aim);
	return toMatrix(active).multiply(rest.invert());
}

function updateMarkers() {
	markers.clear();
	const grip = entry(), active = pose();
	const controller = controllerMatrix();
	controller.decompose(controllerMarker.position, controllerMarker.quaternion, controllerMarker.scale);
	controllerMarker.visible = $('show-ghost').checked;
	for (const side of ['right', 'left']) ghosts[side].node.visible = false;
	if ($('show-ghost').checked && grip.kind === 'weapon' && active.hand === 'right' && !['primary', 'trigger'].includes(current.pose)) {
		const ghost = ghosts[active.hand];
		applyPose(ghost, { ...fromMatrix(controller.clone().multiply(toMatrix(data.rest[active.hand]))), fingers: active.fingers });
		ghost.node.visible = true;
	}
	for (const name in grip.markers || {}) {
		const dot = new THREE.Mesh(new THREE.SphereGeometry(0.004, 10, 8), new THREE.MeshBasicMaterial({ color: name === 'muzzle' ? 0xff7050 : 0xffd060, depthTest: false }));
		dot.position.fromArray(grip.markers[name]).multiplyScalar(grip.scale ?? 1);
		dot.renderOrder = 10;
		markers.add(dot);
	}
	scene.updateMatrixWorld(true);
}

// ---------------------------------------------------------------- gizmo and numbers

function attachGizmo() {
	gizmo.attach(gloves[pose().hand].node);
}

function storeGizmoTarget() {
	const glove = gloves[pose().hand];
	glove.node.updateMatrix();
	Object.assign(pose(), fromMatrix(glove.node.matrix));
	syncTriggerPose();
	updateMarkers();
	setDirty();
}

// The gun hand is the real hand: the right glove stays at its rest on the controller and the
// gun sits in it, so moving the hand on the gun moves the gun in the hand (aim = hand * rest⁻¹).
// The trigger pose shares that placement.
function syncTriggerPose(grip = entry(), from = current.pose) {
	if (grip.kind !== 'weapon' || !grip.poses.primary) return;
	if (from !== 'primary' && from !== 'trigger') return;
	const source = grip.poses[from];
	const hand = toMatrix(source);
	grip.aim = fromMatrix(hand.clone().multiply(toMatrix(data.rest.right).invert()));
	for (const name of ['primary', 'trigger']) if (grip.poses[name]) { grip.poses[name].p = [...source.p]; grip.poses[name].q = [...source.q]; }
}

function lockWeaponHands() {
	for (const key in data.grips) {
		const grip = data.grips[key];
		if (grip.kind !== 'weapon' || !grip.aim) continue;
		const hand = fromMatrix(toMatrix(grip.aim).multiply(toMatrix(data.rest.right)));
		for (const name of ['primary', 'trigger']) if (grip.poses[name]) { grip.poses[name].p = hand.p; grip.poses[name].q = hand.q; }
		syncTriggerFingers(grip);
	}
}

// The trigger pose is the main grip with only the index finger changed: every other bone is
// copied from the main grip.
function syncTriggerFingers(grip = entry()) {
	if (grip.kind !== 'weapon' || !grip.poses.primary || !grip.poses.trigger) return;
	const from = grip.poses.primary.fingers || {}, to = grip.poses.trigger.fingers = grip.poses.trigger.fingers || {};
	for (const bone in from) if (!bone.startsWith('Index_')) to[bone] = [...from[bone]];
}

// Fingers the current pose may change (only the index on the trigger pose).
function editableFingers() {
	return entry().kind === 'weapon' && current.pose === 'trigger' ? ['Index'] : Object.keys(FINGERS);
}

function target() { return pose(); }

function refreshNumbers() {
	const t = target();
	const euler = new THREE.Euler().setFromQuaternion(quat(t.q), 'YXZ');
	$('px').value = (t.p[0] * 100).toFixed(2);
	$('py').value = (t.p[1] * 100).toFixed(2);
	$('pz').value = (t.p[2] * 100).toFixed(2);
	$('rx').value = (euler.x / DEG).toFixed(1);
	$('ry').value = (euler.y / DEG).toFixed(1);
	$('rz').value = (euler.z / DEG).toFixed(1);
}

function numbersChanged() {
	pushUndo();
	const t = target();
	t.p = ['px', 'py', 'pz'].map((id) => round6(parseFloat($(id).value) / 100));
	const euler = new THREE.Euler(...['rx', 'ry', 'rz'].map((id) => parseFloat($(id).value) * DEG), 'YXZ');
	t.q = qArray(new THREE.Quaternion().setFromEuler(euler));
	applyPose(gloves[pose().hand], pose());
	syncTriggerPose();
	updateMarkers();
	setDirty();
}
for (const id of ['px', 'py', 'pz', 'rx', 'ry', 'rz']) $(id).addEventListener('change', numbersChanged);

// ---------------------------------------------------------------- fingers

function loadFingerState(side, p) {
	const glove = gloves[side];
	fingerState[side] = {};
	for (const name in glove.axes) {
		const stored = p.fingers && p.fingers[name] ? quat(p.fingers[name]) : glove.rest[name].clone();
		fingerState[side][name] = { base: stored, flex: 0, splay: 0, twist: 0 };
	}
}

function jointQuaternion(glove, name, state) {
	const axes = glove.axes[name];
	return state.base.clone()
		.multiply(new THREE.Quaternion().setFromAxisAngle(axes.flex, state.flex * DEG))
		.multiply(new THREE.Quaternion().setFromAxisAngle(axes.splay, state.splay * DEG))
		.multiply(new THREE.Quaternion().setFromAxisAngle(axes.twist, state.twist * DEG));
}

function writeFingers(side = pose().hand, p = pose()) {
	const glove = gloves[side];
	p.fingers = p.fingers || {};
	for (const name in fingerState[side]) {
		const q = jointQuaternion(glove, name, fingerState[side][name]);
		glove.bones[name].quaternion.copy(q);
		p.fingers[name] = qArray(q);
	}
	syncTriggerFingers();
	if (p === pose() && current.pose === 'trigger' && entry().kind === 'weapon') {
		// Non-index bones stay the main grip's.
		for (const name in p.fingers) {
			if (name.startsWith('Index_') || !glove.bones[name]) continue;
			glove.bones[name].quaternion.copy(quat(p.fingers[name]));
			if (fingerState[side][name]) fingerState[side][name] = { base: quat(p.fingers[name]), flex: 0, splay: 0, twist: 0 };
		}
	}
	glove.node.updateMatrixWorld(true);
}

// Finger curl 0..1 between the open and closed hand (like the trigger / grip curl in game).
function setCurl(side, finger, t) {
	const glove = gloves[side];
	for (const name of FINGERS[finger]) {
		if (!glove.axes[name]) continue;
		const state = fingerState[side][name];
		state.base = glove.axes[name].open.clone().slerp(glove.axes[name].closed, t);
		state.flex = state.splay = state.twist = 0;
	}
}

function buildFingerPanel() {
	const side = pose().hand, box = $('fingers');
	box.innerHTML = '';
	if (editableFingers().length < 5) box.innerHTML = '<p class="hint">Gatilho puxado: igual à empunhadura, só o indicador muda.</p>';
	for (const finger of editableFingers()) {
		const details = document.createElement('details');
		details.className = 'finger';
		const summary = document.createElement('summary');
		summary.innerHTML = `<span>${FINGER_NAMES[finger]}</span>`;
		const curl = document.createElement('input');
		curl.type = 'range'; curl.min = 0; curl.max = 100; curl.value = Math.round(curlOf(side, finger) * 100);
		curl.title = 'Fecha o dedo inteiro (0 aberto, 100 fechado)';
		curl.addEventListener('pointerdown', pushUndo);
		curl.addEventListener('input', () => { setCurl(side, finger, curl.value / 100); writeFingers(); setDirty(); buildJointSliders(details, side, finger); });
		const fit = document.createElement('button');
		fit.className = 'tool'; fit.textContent = 'encaixar'; fit.title = 'Fecha só este dedo até encostar';
		fit.onclick = (event) => { event.preventDefault(); pushUndo(); fitFinger(side, finger); writeFingers(); setDirty(); buildFingerPanel(); };
		summary.append(curl, fit);
		details.appendChild(summary);
		buildJointSliders(details, side, finger);
		box.appendChild(details);
	}
}

function buildJointSliders(details, side, finger) {
	for (const row of details.querySelectorAll('.joint')) row.remove();
	for (const name of FINGERS[finger]) {
		const state = fingerState[side][name];
		if (!state) continue;
		const row = document.createElement('div');
		row.className = 'joint';
		row.innerHTML = `<span>${JOINT_NAMES[name.split('_')[1]] || name}</span>`;
		for (const [field, min, max] of [['flex', -40, 110], ['splay', -35, 35], ['twist', -35, 35]]) {
			const slider = document.createElement('input');
			slider.type = 'range'; slider.min = min; slider.max = max; slider.step = 0.5; slider.value = state[field];
			slider.title = `${field} ${state[field]}°`;
			slider.addEventListener('pointerdown', pushUndo);
			slider.addEventListener('input', () => { state[field] = parseFloat(slider.value); slider.title = `${field} ${slider.value}°`; writeFingers(); setDirty(); });
			row.appendChild(slider);
		}
		details.appendChild(row);
	}
}

function curlOf(side, finger) {
	const glove = gloves[side];
	const name = FINGERS[finger][1];
	const axes = glove.axes[name];
	const state = fingerState[side][name];
	const q = jointQuaternion(glove, name, state);
	const total = axes.open.angleTo(axes.closed);
	return total > 1e-4 ? Math.min(1, axes.open.angleTo(q) / total) : 0;
}

// ---------------------------------------------------------------- clipping

function buildColliders() {
	colliders = [];
	for (const mesh of models.get(entry().model).meshes) {
		if (!mesh.visible) continue;
		const geometry = mesh.geometry.clone();
		geometry.applyMatrix4(mesh.matrixWorld);
		geometry.computeBoundsTree();
		geometry.computeBoundingBox();
		colliders.push({ mesh, geometry });
	}
}

// Inside test by ray parity, three directions, majority vote (robust to rays through edges).
const RAYS = [new THREE.Vector3(0.577, 0.577, 0.577), new THREE.Vector3(-0.71, 0.1, 0.69).normalize(), new THREE.Vector3(0.2, -0.95, -0.24).normalize()];
const _ray = new THREE.Ray();
function insideOf(geometry, point) {
	let votes = 0;
	for (const direction of RAYS) {
		_ray.set(point, direction);
		if (geometry.boundsTree.raycast(_ray, THREE.DoubleSide).length % 2 === 1) votes++;
	}
	return votes >= 2;
}

// Signed distance to the object's parts: negative inside.
function objectDistance(point) {
	let best = Infinity, inside = false, nearest = null;
	for (const collider of colliders) {
		const hit = collider.geometry.boundsTree.closestPointToPoint(point, {}, 0, 0.08);
		if (!hit) continue;
		const within = hit.distance > CLIP * 0.5 && insideOf(collider.geometry, point);
		const signed = within ? -hit.distance : hit.distance;
		// Inside any part wins; otherwise keep the closest surface.
		if (signed < 0 && (!inside || signed < best)) { best = signed; inside = true; nearest = hit.point.clone(); }
		else if (!inside && signed < best) { best = signed; nearest = hit.point.clone(); }
	}
	return { distance: best, point: nearest };
}

function skin(glove) {
	glove.node.updateMatrixWorld(true);
	const position = glove.surface.attributes.position;
	for (let i = 0; i < glove.positions.length; i++) {
		glove.mesh.getVertexPosition(i, glove.positions[i]);
		glove.positions[i].applyMatrix4(glove.mesh.matrixWorld);
		position.setXYZ(i, glove.positions[i].x, glove.positions[i].y, glove.positions[i].z);
	}
	position.needsUpdate = true;
	if (glove.surface.boundsTree) glove.surface.boundsTree.refit(); else glove.surface.computeBoundsTree();
}

function objectVertices() {
	if (!objectVertices.cache || objectVertices.key !== colliders) {
		const points = [];
		for (const collider of colliders) {
			const position = collider.geometry.attributes.position;
			for (let i = 0; i < position.count; i++) points.push(new THREE.Vector3().fromBufferAttribute(position, i));
		}
		objectVertices.cache = points;
		objectVertices.key = colliders;
	}
	return objectVertices.cache;
}

// Object points inside the glove surface (thin parts such as a trigger blade that pass between
// the glove vertices). Returns the glove bones those points are buried in.
function objectInsideGlove(glove, filter = null) {
	const result = [];
	const box = new THREE.Box3().setFromPoints(filter ? glove.positions.filter((_, i) => filter.has(glove.dominant[i])) : glove.positions).expandByScalar(0.002);
	const index = glove.surface.index;
	for (const point of objectVertices()) {
		if (!box.containsPoint(point)) continue;
		const hit = glove.surface.boundsTree.closestPointToPoint(point, {}, 0, 0.012);
		if (!hit || hit.distance < CLIP) continue;
		if (!insideOf(glove.surface, point)) continue;
		const face = hit.faceIndex * 3;
		const bone = glove.dominant[index.getX(face)];
		if (filter && !filter.has(bone)) continue;
		result.push({ point, bone, depth: hit.distance, surface: hit.point.clone() });
	}
	return result;
}

// Full check of one glove against the object.
function check(glove) {
	skin(glove);
	const clipped = [], touching = new Set();
	let depth = 0;
	for (let i = 0; i < glove.positions.length; i++) {
		const hit = objectDistance(glove.positions[i]);
		if (hit.distance < -CLIP) {
			clipped.push({ point: glove.positions[i].clone(), bone: glove.dominant[i], depth: -hit.distance });
			depth = Math.max(depth, -hit.distance);
		}
		if (hit.distance < TOUCH) touching.add(glove.dominant[i].split('_')[0]);
	}
	const reverse = objectInsideGlove(glove);
	for (const item of reverse) depth = Math.max(depth, item.depth);
	const palm = clipped.filter((item) => PALM_BONES.includes(item.bone)).length;
	return { clipped, reverse, palm, fingers: clipped.length - palm + reverse.length, depth, touching };
}

// Penetration of one finger from a joint down to the tip.
function fingerClips(glove, bones) {
	skin(glove);
	for (let i = 0; i < glove.positions.length; i++) {
		if (!bones.has(glove.dominant[i])) continue;
		if (objectDistance(glove.positions[i]).distance < -CLIP) return true;
	}
	return objectInsideGlove(glove, bones).length > 0;
}

function fingerTouches(glove, bones) {
	for (let i = 0; i < glove.positions.length; i++) {
		if (!bones.has(glove.dominant[i])) continue;
		if (objectDistance(glove.positions[i]).distance < TOUCH) return true;
	}
	return false;
}

// Keep the finger's shape but make it rest on the object: joints that go through it open
// (tip first) just enough, then joints that float close (base first) until they touch.
function fitFinger(side, finger, close = true) {
	const glove = gloves[side];
	const states = fingerState[side];
	const joints = FIT_JOINTS[finger];
	const chain = FINGERS[finger];
	const probe = () => { for (const name in states) glove.bones[name].quaternion.copy(jointQuaternion(glove, name, states[name])); };
	const segment = (joint) => new Set(chain.slice(chain.indexOf(joint)));
	// Bake slider offsets into the base so searches start from the current shape.
	for (const joint of joints) {
		const state = states[joint];
		state.base = jointQuaternion(glove, joint, state);
		state.flex = state.splay = state.twist = 0;
	}
	const search = (state, bones, from, to) => {
		// Largest move from `from` towards `to` that stays clear (binary search on a clear start).
		let clear = from, blocked = to;
		for (let step = 0; step < 7; step++) {
			state.flex = (clear + blocked) / 2;
			probe();
			if (fingerClips(glove, bones)) blocked = state.flex; else clear = state.flex;
		}
		state.flex = clear;
		probe();
	};
	// 1. Out of the object, tip first.
	for (const joint of [...joints].reverse()) {
		const bones = segment(joint), state = states[joint];
		probe();
		if (!fingerClips(glove, bones)) continue;
		const opening = -(glove.axes[joint].open.angleTo(state.base) / DEG) - 25;
		state.flex = opening;
		probe();
		if (fingerClips(glove, bones)) continue;   // the base joint must move too
		// Binary search from the clear (opened) side back towards the pose.
		let clear = opening, blocked = 0;
		for (let step = 0; step < 7; step++) {
			state.flex = (clear + blocked) / 2;
			probe();
			if (fingerClips(glove, bones)) blocked = state.flex; else clear = state.flex;
		}
		state.flex = clear;
		probe();
	}
	// 2. Onto the object, base first.
	for (const joint of close ? joints : []) {
		const bones = segment(joint), state = states[joint];
		probe();
		if (fingerClips(glove, bones) || fingerTouches(glove, bones)) continue;
		const room = glove.axes[joint].range / DEG + 15 - glove.axes[joint].open.angleTo(jointQuaternion(glove, joint, state)) / DEG;
		const start = state.flex;
		let found = null;
		for (let angle = start + 3; angle <= start + Math.max(room, 10); angle += 3) {
			state.flex = angle;
			probe();
			if (fingerClips(glove, bones)) { found = angle; break; }
		}
		if (found === null) { state.flex = start + Math.max(room, 10); probe(); continue; }
		search(state, bones, found - 3, found);
	}
	probe();
}

// Search the hand position (orientation kept) for the least clipping and the most contact.
function fitPosition(glove = gloves[pose().hand], range = 0.02, step = 0.005) {
	const { normal, along, across } = palmNormal(glove);
	const axes = [normal, along, across].map((axis) => axis.clone().applyQuaternion(glove.node.quaternion));
	const origin = glove.node.position.clone();
	const score = () => {
		const result = check(glove);
		const depth = result.clipped.reduce((sum, item) => sum + item.depth, 0) + result.reverse.reduce((sum, item) => sum + item.depth, 0);
		return depth * 1000 + (result.clipped.length + result.reverse.length) * 0.5 - result.touching.size * 3;
	};
	let best = { score: score(), offset: [0, 0, 0] };
	for (const [span, stride] of [[range, step], [step, step / 2]]) {
		const centre = best.offset;
		for (let a = -span; a <= span + 1e-9; a += stride) for (let b = -span; b <= span + 1e-9; b += stride) for (let c = -span; c <= span + 1e-9; c += stride) {
			const offset = [centre[0] + a, centre[1] + b, centre[2] + c];
			glove.node.position.copy(origin).addScaledVector(axes[0], offset[0]).addScaledVector(axes[1], offset[1]).addScaledVector(axes[2], offset[2]);
			glove.node.updateMatrixWorld(true);
			const value = score();
			if (value < best.score) best = { score: value, offset };
		}
	}
	glove.node.position.copy(origin).addScaledVector(axes[0], best.offset[0]).addScaledVector(axes[1], best.offset[1]).addScaledVector(axes[2], best.offset[2]);
	glove.node.updateMatrixWorld(true);
	return best;
}

function fitAllFingers(side = pose().hand) {
	for (const finger of editableFingers()) fitFinger(side, finger);
	writeFingers(side);
}

// Move the hand out of the object until the palm no longer goes through it (glove points in
// the object and object corners in the glove).
function resolvePalm(glove = gloves[pose().hand]) {
	const palmBones = new Set(PALM_BONES);
	for (let step = 0; step < 40; step++) {
		skin(glove);
		let push = null, worst = 0;
		for (let i = 0; i < glove.positions.length; i++) {
			if (!palmBones.has(glove.dominant[i])) continue;
			const hit = objectDistance(glove.positions[i]);
			if (hit.distance < -CLIP && -hit.distance > worst) { worst = -hit.distance; push = hit.point.clone().sub(glove.positions[i]); }
		}
		for (const item of objectInsideGlove(glove, palmBones)) {
			if (item.depth > worst) { worst = item.depth; push = item.point.clone().sub(item.surface); }
		}
		if (!push) return true;
		push.setLength(push.length() + 0.0008);
		glove.node.position.add(push);
		glove.node.updateMatrixWorld(true);
	}
	return false;
}

// Hand frame in the hand node's frame, from the open glove: along (wrist -> middle knuckle),
// across (index knuckle -> little knuckle), normal (out of the palm, the way the fingers close),
// palm (centre of the palm skin).
function palmNormal(glove) {
	// Not cached: the wrist rotation is part of the pose (nxr poses turn it).
	const saved = {};
	for (const name in glove.bones) saved[name] = glove.bones[name].quaternion.clone();
	const local = (name) => glove.node.worldToLocal(glove.bones[name].getWorldPosition(new THREE.Vector3()));
	const setPose = (which) => {
		for (const name in glove.axes) glove.bones[name].quaternion.copy(glove.axes[name][which]);
		glove.node.updateMatrixWorld(true);
	};
	setPose('closed');
	const closedTip = local('Middle_Distal');
	setPose('open');
	const wrist = local('Wrist'), knuckle = local('Middle_Proximal'), index = local('Index_Proximal'), little = local('Little_Proximal');
	const openTip = local('Middle_Distal');
	const along = knuckle.clone().sub(wrist).normalize();
	let normal = new THREE.Vector3().crossVectors(little.clone().sub(index), along).normalize();
	if (normal.dot(closedTip.clone().sub(openTip)) < 0) normal.negate();
	const across = new THREE.Vector3().crossVectors(along, normal).normalize();
	if (across.dot(little.clone().sub(index)) < 0) across.negate();
	// Palm skin: the palm-region vertices furthest along the normal, around the palm centre.
	const centre = wrist.clone().add(knuckle).add(index).add(little).add(knuckle).multiplyScalar(0.2);
	skin(glove);
	const inverse = glove.node.matrixWorld.clone().invert();
	let height = 0;
	for (let i = 0; i < glove.positions.length; i++) {
		if (!PALM_BONES.includes(glove.dominant[i])) continue;
		const point = glove.positions[i].clone().applyMatrix4(inverse);
		const offset = point.clone().sub(centre);
		const lateral = offset.clone().sub(normal.clone().multiplyScalar(offset.dot(normal)));
		if (lateral.length() < 0.03) height = Math.max(height, offset.dot(normal));
	}
	const palm = centre.clone().addScaledVector(normal, height);
	for (const name in saved) glove.bones[name].quaternion.copy(saved[name]);
	glove.node.updateMatrixWorld(true);
	glove.frame = { normal, along, across, palm };
	return glove.frame;
}

function touchPalm(glove = gloves[pose().hand]) {
	const { normal } = palmNormal(glove);
	const direction = normal.clone().applyQuaternion(glove.node.quaternion);
	for (let step = 0; step < 60; step++) {
		glove.node.position.addScaledVector(direction, 0.001);
		glove.node.updateMatrixWorld(true);
		skin(glove);
		const clipping = glove.positions.some((point, i) => PALM_BONES.includes(glove.dominant[i]) && objectDistance(point).distance < -CLIP);
		if (clipping) { glove.node.position.addScaledVector(direction, -0.0015); break; }
	}
	glove.node.updateMatrixWorld(true);
}

// Put the object in the palm: one object axis across the palm (index -> little finger), one
// pointing from the object into the palm. centre / thickness default to the visible parts' box.
function placeInPalm(widthAxis, normalAxis, centre = null, thickness = null) {
	const glove = gloves[pose().hand];
	const { normal, along, across, palm } = palmNormal(glove);
	const a1 = (Array.isArray(widthAxis) ? new THREE.Vector3(...widthAxis) : new THREE.Vector3(...AXES[widthAxis])).normalize();
	const a2 = (Array.isArray(normalAxis) ? new THREE.Vector3(...normalAxis) : new THREE.Vector3(...AXES[normalAxis]));
	a2.sub(a1.clone().multiplyScalar(a2.dot(a1))).normalize();
	if (a2.lengthSq() < 0.5) return;
	const a3 = new THREE.Vector3().crossVectors(a1, a2);
	const towardPalm = normal.clone().negate();
	const objectBasis = new THREE.Matrix4().makeBasis(a1, a2, a3);
	const handBasis = new THREE.Matrix4().makeBasis(across, towardPalm, new THREE.Vector3().crossVectors(across, towardPalm));
	const rotation = handBasis.multiply(objectBasis.clone().transpose());
	const box = new THREE.Box3();
	for (const collider of colliders) box.union(collider.geometry.boundingBox);
	const middle = centre ? new THREE.Vector3(...centre) : box.getCenter(new THREE.Vector3());
	const size = box.getSize(new THREE.Vector3());
	const depth = thickness ?? Math.abs(a2.x) * size.x + Math.abs(a2.y) * size.y + Math.abs(a2.z) * size.z;
	// Object in the hand frame: its centre half its thickness off the palm, a bit towards the fingers.
	const contact = palm.clone().addScaledVector(normal, depth / 2 + 0.002);
	const objectInHand = rotation.clone().setPosition(contact.clone().sub(middle.clone().applyMatrix4(rotation)));
	const handInObject = objectInHand.invert();
	handInObject.decompose(glove.node.position, glove.node.quaternion, glove.node.scale);
	glove.node.updateMatrixWorld(true);
}

// Keep the hand's orientation, move it so the grip centre sits on the palm (thickness off it).
function centreInPalm(centre, thickness) {
	const glove = gloves[pose().hand];
	const { normal, palm } = palmNormal(glove);
	const contact = palm.clone().addScaledVector(normal, thickness / 2 + 0.002).applyQuaternion(glove.node.quaternion);
	glove.node.position.copy(new THREE.Vector3(...centre).sub(contact));
	glove.node.updateMatrixWorld(true);
}

function showClip(result) {
	if (clipPoints) { scene.remove(clipPoints); clipPoints = null; }
	if (!result) { $('check-result').textContent = ''; return; }
	const points = [...result.clipped.map((item) => item.point), ...result.reverse.map((item) => item.point)];
	if (points.length) {
		const geometry = new THREE.BufferGeometry().setFromPoints(points);
		clipPoints = new THREE.Points(geometry, new THREE.PointsMaterial({ color: 0xff4040, size: 0.004, depthTest: false }));
		clipPoints.renderOrder = 20;
		scene.add(clipPoints);
	}
	const fingers = [...result.touching].filter((name) => FINGERS[name]).map((name) => FINGER_NAMES[name]);
	$('check-result').innerHTML = result.clipped.length + result.reverse.length === 0
		? `<span class="ok">Sem atravessar.</span> Encostando: ${fingers.join(', ') || 'nenhum dedo'}.`
		: `<span class="bad">Atravessa: palma ${result.palm}, dedos ${result.fingers} pontos (máx ${(result.depth * 1000).toFixed(1)} mm).</span> Encostando: ${fingers.join(', ') || '—'}.`;
}

function checkCurrent() {
	const result = check(gloves[pose().hand]);
	showClip(result);
	return summarize(result);
}

function summarize(result) {
	return { palm: result.palm, fingers: result.fingers, depth_mm: round6(result.depth * 1000), touching: [...result.touching].filter((name) => FINGERS[name]) };
}

async function checkAll() {
	const rows = [];
	const keep = { ...current };
	for (const key in data.grips) {
		await select(key);
		for (const name in entry().poses) {
			await selectPose(name);
			const result = check(gloves[pose().hand]);
			rows.push({ key, pose: name, ...summarize(result) });
		}
	}
	await select(keep.key, keep.pose);
	renderReport(rows);
	return rows;
}

function renderReport(rows) {
	const table = $('report');
	table.innerHTML = '<tr><th>Peça</th><th>Pose</th><th>Atravessa</th><th>Dedos encostando</th></tr>';
	for (const row of rows) {
		const tr = document.createElement('tr');
		const bad = row.palm + row.fingers;
		tr.innerHTML = `<td>${data.grips[row.key].label}</td><td>${POSE_NAMES[row.pose] || row.pose}</td><td class="${bad ? 'bad' : 'ok'}">${bad ? `${bad} (${row.depth_mm.toFixed(1)} mm)` : 'não'}</td><td>${row.touching.length}</td>`;
		tr.onclick = () => select(row.key, row.pose);
		table.appendChild(tr);
	}
}

function updateMarksInList() {}

// ---------------------------------------------------------------- editing commands

function pushUndo() {
	undoStack.push(JSON.stringify({ key: current.key, pose: current.pose, grip: entry() }));
	if (undoStack.length > 100) undoStack.shift();
}

async function undo() {
	const last = undoStack.pop();
	if (!last) return;
	const state = JSON.parse(last);
	data.grips[state.key] = state.grip;
	await select(state.key, state.pose);
	setDirty();
}

function setDirty(value = true) {
	dirty = value;
	$('save').textContent = dirty ? 'Salvar •' : 'Salvar';
}

async function save() {
	const response = await fetch('/api/grips', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(data) });
	if (!response.ok) { status('Erro ao salvar: ' + await response.text()); return false; }
	setDirty(false);
	status('Salvo em vr_grips.json. O jogo recarrega sozinho.');
	return true;
}

function status(text) { $('status').textContent = text; }

function afterHandEdit() {
	const glove = gloves[pose().hand];
	glove.node.updateMatrix();
	Object.assign(pose(), fromMatrix(glove.node.matrix));
	syncTriggerPose();
	writeFingers();
	updateMarkers();
	refreshNumbers();
	setDirty();
}

$('save').onclick = save;
$('undo').onclick = undo;
$('mode-translate').onclick = () => setMode('translate');
$('mode-rotate').onclick = () => setMode('rotate');
$('space').onclick = toggleSpace;
$('fit-fingers').onclick = () => { pushUndo(); fitAllFingers(); setDirty(); buildFingerPanel(); showClip(check(gloves[pose().hand])); };
$('fit-palm').onclick = () => { pushUndo(); resolvePalm(); afterHandEdit(); showClip(check(gloves[pose().hand])); };
$('touch-palm').onclick = () => { pushUndo(); touchPalm(); afterHandEdit(); showClip(check(gloves[pose().hand])); };
$('open-hand').onclick = () => { pushUndo(); for (const finger of editableFingers()) setCurl(pose().hand, finger, 0); writeFingers(); setDirty(); buildFingerPanel(); };
$('fist').onclick = () => { pushUndo(); for (const finger of editableFingers()) setCurl(pose().hand, finger, 1); writeFingers(); setDirty(); buildFingerPanel(); };
$('mirror').onclick = () => { pushUndo(); mirrorFromOther(); };
$('place').onclick = () => { pushUndo(); placeInPalm($('axis-width').value, $('axis-normal').value); afterHandEdit(); };
$('fit-position').onclick = () => { pushUndo(); status('Procurando posição…'); setTimeout(() => { fitPosition(); afterHandEdit(); showClip(check(gloves[pose().hand])); status('Posição ajustada.'); }, 10); };
$('check').onclick = checkCurrent;
$('check-all').onclick = checkAll;
$('show-other').onchange = () => selectPose(current.pose);
$('show-ghost').onchange = updateMarkers;
$('xray').onchange = () => { for (const model of models.values()) for (const mesh of model.meshes) { mesh.material.transparent = $('xray').checked; mesh.material.opacity = $('xray').checked ? 0.3 : 1; mesh.material.depthWrite = !$('xray').checked; mesh.material.needsUpdate = true; } };
$('quad').onclick = () => setQuad(!quad);
$('export').onclick = () => {
	const link = document.createElement('a');
	link.href = URL.createObjectURL(new Blob([JSON.stringify(data, null, '\t')], { type: 'application/json' }));
	link.download = 'vr_grips.json';
	link.click();
};
$('import').onchange = async (event) => {
	const file = event.target.files[0];
	if (!file) return;
	const imported = JSON.parse(await file.text());
	if (!imported.grips) { status('Arquivo sem "grips".'); return; }
	data = imported;
	buildList();
	await select(Object.keys(data.grips)[0]);
	setDirty();
};
for (const id of ['axis-width', 'axis-normal']) for (const axis in AXES) $(id).add(new Option(axis, axis));
$('axis-width').value = '+X';
$('axis-normal').value = '+Z';

function setMode(mode) {
	gizmo.setMode(mode);
	$('mode-translate').classList.toggle('on', mode === 'translate');
	$('mode-rotate').classList.toggle('on', mode === 'rotate');
}

function toggleSpace() {
	gizmo.setSpace(gizmo.space === 'local' ? 'world' : 'local');
	$('space').textContent = gizmo.space === 'local' ? 'Eixos: local' : 'Eixos: peça';
}

function mirrorFromOther() {
	const grip = entry();
	const active = pose();
	const source = grip.poses[current.pose === 'left' ? 'right' : 'left'];
	if (!source) return;
	active.p = [-source.p[0], source.p[1], source.p[2]];
	active.q = mirrorQ(source.q);
	active.fingers = {};
	for (const name in source.fingers) active.fingers[name] = mirrorQ(source.fingers[name]);
	// Everything else the pose carries (shown parts...) too.
	for (const key in source) if (!['hand', 'p', 'q', 'fingers'].includes(key) && !key.startsWith('_')) active[key] = JSON.parse(JSON.stringify(source[key]));
	selectPose(current.pose);
	setDirty();
}

function frameView() {
	const box = new THREE.Box3();
	for (const collider of colliders) box.union(collider.geometry.boundingBox);
	box.expandByObject(gloves[pose().hand].node);
	const centre = box.getCenter(new THREE.Vector3());
	const radius = box.getSize(new THREE.Vector3()).length() / 2;
	const direction = camera.position.clone().sub(orbit.target).normalize();
	orbit.target.copy(centre);
	camera.position.copy(centre).addScaledVector(direction, radius / Math.sin(camera.fov * DEG / 2) * 1.1);
}

window.addEventListener('keydown', (event) => {
	if (event.target.tagName === 'INPUT' && event.target.type !== 'range' && event.target.type !== 'checkbox') return;
	if (event.ctrlKey && event.key === 's') { event.preventDefault(); save(); }
	else if (event.ctrlKey && event.key === 'z') { event.preventDefault(); undo(); }
	else if (event.ctrlKey || event.altKey) return;
	else if (FLY_KEYS.has(event.code)) { held.add(event.code); event.preventDefault(); }
	else if (event.key === 'g') setMode('translate');
	else if (event.key === 'r') setMode('rotate');
	else if (event.key === 'x') toggleSpace();
	else if (event.key === 'f') frameView();
});
window.addEventListener('keyup', (event) => held.delete(event.code));
window.addEventListener('blur', () => held.clear());

// Weapon scale: the whole gun grows around its origin. Hand poses, the aim and the markers
// move with it so the hands stay on the same spots of the gun (the gloves keep their size).
function setScale(percent) {
	const grip = entry();
	const next = Math.min(3, Math.max(0.25, percent / 100));
	const previous = grip.scale ?? 1;
	if (Math.abs(next - previous) < 1e-6) return;
	pushUndo();
	const ratio = next / previous;
	for (const name in grip.poses) grip.poses[name].p = grip.poses[name].p.map((v) => round6(v * ratio));
	if (grip.aim) grip.aim.p = grip.aim.p.map((v) => round6(v * ratio));
	if (Math.abs(next - 1) < 1e-6) delete grip.scale; else grip.scale = round6(next);
	setDirty();
	select(current.key, current.pose);
}
$('scale').addEventListener('change', () => setScale(parseFloat($('scale').value)));
$('scale-reset').onclick = () => setScale(100);
window.addEventListener('beforeunload', (event) => { if (dirty) { event.preventDefault(); event.returnValue = ''; } });

// ---------------------------------------------------------------- start

async function start() {
	resize();
	frame();
	[data, handPoses] = await Promise.all([fetch('/api/grips').then((r) => r.json()), fetch('/hand_poses.json').then((r) => r.json()), loadTriggerAngles()]);
	for (const side of ['right', 'left']) {
		gloves[side] = await loadGlove(side, false);
		ghosts[side] = await loadGlove(side, true);
	}
	lockWeaponHands();
	buildList();
	await select(Object.keys(data.grips)[0]);
	frameView();
	status('Pronto. Ajuste a mão e salve: o jogo lê renderers/godot/project/vr_grips.json.');
}

// Scripting hooks (tests, batch fitting from the browser console).
window.editor = {
	get data() { return data; }, select, selectPose, check: checkCurrent, checkAll, fitAllFingers, fitFinger: (finger, close = true) => { fitFinger(pose().hand, finger, close); writeFingers(); },
	resolvePalm: () => { resolvePalm(); afterHandEdit(); },
	fitPosition: (range, step) => { const best = fitPosition(undefined, range, step); afterHandEdit(); return best; }, touchPalm: () => { touchPalm(); afterHandEdit(); },
	place: (width, normal, centre = null, thickness = null) => { placeInPalm(width, normal, centre, thickness); afterHandEdit(); }, setCurl: (finger, t) => { setCurl(pose().hand, finger, t); writeFingers(); },
	setJoint: (name, field, value) => { fingerState[pose().hand][name][field] = value; writeFingers(); },
	centre: (centre, thickness) => { centreInPalm(centre, thickness); afterHandEdit(); },
	mirror: mirrorFromOther, save, frameView, refresh: () => selectPose(current.pose),
	setHand: (p, q) => { if (p) pose().p = p; if (q) pose().q = q; applyPose(gloves[pose().hand], pose()); syncTriggerPose(); updateMarkers(); refreshNumbers(); setDirty(); },
	// Review layout: canvas only, four sides.
	frameHand: (on = true) => { quadOnHand = on; placeQuadCameras(); },
	review: (on = true) => { for (const aside of document.querySelectorAll('aside')) aside.style.display = on ? 'none' : ''; document.body.style.gridTemplateColumns = on ? '1fr' : ''; setQuad(on); },
	xray: (on = true) => { $('xray').checked = on; $('xray').onchange(); },
	clipBones: () => { const result = check(gloves[pose().hand]); const count = {}; for (const item of [...result.clipped, ...result.reverse]) count[item.bone] = Math.max(count[item.bone] || 0, Math.round(item.depth * 1000)); return count; },
	look: async (key, name) => { if (key) await select(key, name); $('show-other').checked = false; await selectPose(current.pose); return summarize(check(gloves[pose().hand])); },
	camera, orbit, current, setQuad, placeQuadCameras, gloves, scene, models, skin, THREE,
};

start().catch((error) => { status('Erro: ' + error.message); console.error(error); });
