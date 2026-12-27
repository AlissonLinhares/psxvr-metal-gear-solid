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
import { AIMS, HEIGHTS, gunFrame, readLimits, solveArm, watchBehind } from './arm.js';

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
	right: 'Mão direita', left: 'Mão esquerda', pin: 'Pino', remote: 'Detonador',
	primary_left: 'Empunhadura (esq.)', trigger_left: 'Gatilho (esq.)', secondary_right: 'Apoio (dir.)', slide_right: 'Ferrolho (dir.)',
	magazine_right: 'Carregador (dir.)', pin_right: 'Pino (dir.)', remote_right: 'Detonador (dir.)',
	closed: 'Segurando', closed_right: 'Segurando (dir.)', pinch: 'Pinça (virar folha)', pinch_left: 'Pinça (esq.)' };
// Main gun hand poses (the gun hangs on the controller's aim pose): right, and the gun's own
// left-hand grip used when the left hand is the main one (hand swap in the game).
const MAIN_POSES = { primary: 'right', trigger: 'right', primary_left: 'left', trigger_left: 'left' };
const aimKey = (side) => (side === 'left' ? 'aim_left' : 'aim');
const mainPoseNames = (side) => (side === 'left' ? ['primary_left', 'trigger_left'] : ['primary', 'trigger']);
// Own poses for the swapped hand (game: vr_grips.gd pose_for): "<name>_<side>"; ordnance's
// main hand "right" becomes "left".
const SWAPPED = { weapon: { primary: 'primary_left', trigger: 'trigger_left', secondary: 'secondary_right', slide: 'slide_right', magazine: 'magazine_right' },
	ordnance: { right: 'left', pin: 'pin_right', remote: 'remote_right' },
	// The field manual (item/manual): one pose per hand for every state; the other hand turns pages.
	item: { closed: 'closed_right', pinch: 'pinch_left' } };
// Field manual preview state (the hand pose is the same in all of them): closed, open, page turning.
const MANUAL_VIEWS = { closed: ['Fechada', {}], open: ['Aberta', { Front: 180 }], turning: ['Folheando', { Front: 180, Leaf: 90 }] };
let manualView = 'closed';
// The preview state for a pose (one pose per hand for every state of the magazine).
const manualViewFor = () => manualView;
// Page surfaces of the field manual: plain paper here (the game puts the page images on them).
const PAGE_MESHES = new Set(['CoverArt', 'BackArt', 'PageLeft', 'PageRight', 'LeafFront', 'LeafBack']);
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
	else if (editTarget) buildShapeFields();
	else refreshNumbers();
});
gizmo.addEventListener('objectChange', () => {
	if (editTarget) { storeShapeFromMesh(); return; }
	storeGizmoTarget();
	refreshNumbers(false);
});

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
	node.updateMatrixWorld(true);
	const glove = { side, node, mesh, bones, rest, material, wristRest: node.matrixWorld.clone().invert().multiply(bones.Wrist.matrixWorld).invert() };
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
		const page = PAGE_MESHES.has(child.name) || PAGE_MESHES.has(child.parent && child.parent.name);
		child.material = page ? new THREE.MeshStandardMaterial({ color: 0xd8d8d0, roughness: 0.6, side: THREE.DoubleSide })
			: new THREE.MeshStandardMaterial({ map: albedo, color: albedo ? 0xffffff : 0x888888, roughness: 0.6, metalness: 0.2 });
		meshes.push(child);
	});
	// Hinged parts (field manual Front / Leaf) and their rest, for the pose's "turns".
	const hinges = {};
	for (const name of ['Front', 'Leaf']) {
		const node = root.getObjectByName(name);
		if (node) hinges[name] = { node, rest: node.quaternion.clone() };
	}
	// The trigger part and its rest, so the trigger pose can show it at the end of its travel.
	const trigger = root.getObjectByName('Trigger') || null;
	const model = { root, meshes, hinges, trigger, triggerRest: trigger ? trigger.quaternion.clone() : null, triggerRestPosition: trigger ? trigger.position.clone() : null };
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
	const header = document.createElement('div');
	header.className = 'group';
	header.textContent = 'Corpo';
	list.appendChild(header);
	const body = document.createElement('button');
	body.dataset.key = BODY;
	body.textContent = 'Zonas do corpo';
	body.onclick = () => select(BODY);
	list.appendChild(body);
	const hands = document.createElement('button');
	hands.dataset.key = HANDS;
	hands.textContent = 'Mãos (bola de toque)';
	hands.onclick = () => select(HANDS);
	list.appendChild(hands);
}

async function select(key, poseName = null) {
	if (key === BODY) return selectBody();
	if (key === HANDS) return selectHands();
	leaveBody();
	if (current.key !== key) editTarget = null;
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
	// Start from what the game does today: regions without shapes get the built-in reach.
	if (fillDefaultColliders(grip)) { buildColliderPanel(); buildShapeMeshes(); }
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
	// Field manual: one pose per hand; see it on the magazine closed, open or turning a page.
	if (entry().regions) {
		const row = document.createElement('div');
		row.className = 'row';
		const label = document.createElement('label');
		label.textContent = 'Ver revista:';
		row.appendChild(label);
		for (const view in MANUAL_VIEWS) {
			const button = document.createElement('button');
			button.className = 'tool' + (view === manualView ? ' on' : '');
			button.textContent = MANUAL_VIEWS[view][0];
			button.title = 'A mão fica igual em todos: confira se os dedos atravessam a revista assim';
			button.onclick = () => { manualView = view; buildPoseTabs(); selectPose(current.pose); };
			row.appendChild(button);
		}
		box.appendChild(row);
	}
	// Hand swap: own poses for when the left hand holds the gun / charge (else the game mirrors).
	const grip = entry(), swapped = SWAPPED[grip.kind];
	if (!swapped) return;
	const missing = Object.keys(swapped).filter((name) => grip.poses[name] && !grip.poses[swapped[name]] && grip.poses[name].hand !== swapped[name]);
	if (missing.length) {
		const add = document.createElement('button');
		add.className = 'tool';
		add.textContent = '+ poses da mão trocada';
		add.title = 'Cria poses próprias para quando a mão esquerda segura (e a direita apoia), começando do espelho que o jogo usa hoje. Assim dá para afastar o relógio e endireitar a mão.';
		add.onclick = () => { pushUndo(); addSwappedPoses(); };
		box.appendChild(add);
	}
	if (Object.values(swapped).includes(current.pose)) {
		const remove = document.createElement('button');
		remove.className = 'tool';
		remove.textContent = 'Apagar esta pose';
		remove.title = 'Volta a usar o espelho da outra mão no jogo';
		remove.onclick = () => { pushUndo(); removeSwappedPose(); };
		box.appendChild(remove);
	}
}

function addSwappedPoses() {
	const grip = entry(), swapped = SWAPPED[grip.kind];
	for (const name in swapped) {
		const base = grip.poses[name];
		if (!base || grip.poses[swapped[name]]) continue;
		const side = base.hand === 'right' ? 'left' : 'right';
		const [axis, plane] = mirrorPlane(grip, name);
		grip.poses[swapped[name]] = mirroredPose(base, axis, plane, side);
	}
	if (grip.kind === 'weapon' && grip.aim && !grip.aim_left) {
		// The game's mirror of the aim pose (vr_guns.gd gun_in_hand for the left hand).
		grip.aim_left = fromMatrix(new THREE.Matrix4().makeScale(-1, 1, 1).multiply(toMatrix(grip.aim)).multiply(new THREE.Matrix4().makeScale(-1, 1, 1)));
	}
	lockWeaponHands();
	setDirty();
	select(current.key, swapped[current.pose] && grip.poses[swapped[current.pose]] ? swapped[current.pose] : current.pose);
}

function removeSwappedPose() {
	const grip = entry();
	delete grip.poses[current.pose];
	if (grip.kind === 'weapon' && !grip.poses.primary_left) delete grip.aim_left;
	if (current.pose === 'primary_left' && grip.poses.trigger_left) delete grip.poses.trigger_left;
	if (current.pose === 'trigger_left' && grip.poses.primary_left) { delete grip.poses.primary_left; delete grip.aim_left; }
	setDirty();
	select(current.key);
}

async function selectPose(name) {
	if (bodyMode) return;
	current.pose = name;
	for (const [index, button] of [...$('poses').children].entries()) button.classList.toggle('on', Object.keys(entry().poses)[index] === name);
	const grip = entry(), active = pose();
	// Parts shown (and collided with) for this pose: a magazine pose only has the magazine.
	const hidden = new Set(grip.hidden || []);
	const parts = active.parts ? new Set(active.parts) : null;
	for (const mesh of models.get(grip.model).meshes) {
		mesh.visible = !hidden.has(mesh.name) && (!parts || parts.has(mesh.name));
	}
	placeTrigger(grip, name === 'trigger' || name === 'trigger_left' ? 1 : 0);
	placeHinges(grip, active);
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
	buildColliderPanel();
	buildShapeMeshes();
	attachGizmo();
	updateMarkers();
	refreshNumbers();
	showClip(null);
	$('place-row').style.display = grip.kind === 'weapon' && current.pose !== 'magazine' ? 'none' : '';
	const swappedFrom = swappedBase(grip, name);
	$('mirror').style.display = swappedFrom || (grip.kind === 'item' && grip.poses.right && grip.poses.left && (name === 'right' || name === 'left')) ? '' : 'none';
	$('mirror').textContent = swappedFrom ? 'Copiar espelho da outra mão' : name === 'left' ? 'Copiar da mão direita' : 'Copiar da mão esquerda';
	$('hud').textContent = `${grip.label} · ${POSE_NAMES[name] || name} · mão ${active.hand === 'right' ? 'direita' : 'esquerda'}` + (grip.regions ? ` · revista ${MANUAL_VIEWS[manualViewFor(name)][0].toLowerCase()}` : '');
	updateMarksInList();
	if (quad) placeQuadCameras();
}

// Hinged parts: {node: degrees about its hinge (local Z)}; the field manual's Front opens
// 0 -> 180, its Leaf (a page being turned) shows only when it has a turn. The field manual shows
// the preview state picked under the pose tabs (the hand keeps its one pose in all of them).
function placeHinges(grip, active) {
	const model = models.get(grip.model);
	const turns = grip.regions ? MANUAL_VIEWS[manualViewFor(current.pose)][1] : (active.turns || {});
	for (const name in model.hinges) {
		const hinge = model.hinges[name];
		const angle = turns[name] ?? 0;
		hinge.node.quaternion.copy(hinge.rest).multiply(new THREE.Quaternion().setFromAxisAngle(new THREE.Vector3(0, 0, 1), angle * DEG));
		if (name === 'Leaf') hinge.node.visible = name in turns;
	}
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
		readLimits(await fetch('/res/vr_body.gd').then((r) => (r.ok ? r.text() : '')));
		const chunks = source.split('"grips": "').slice(1);
		for (const chunk of chunks) {
			const key = chunk.slice(0, chunk.indexOf('"'));
			if (!key || key in triggerSettings) continue;
			const value = (name) => { const match = chunk.match(new RegExp(`"trigger_${name}":\\s*(-?[\\d.]+)`)); return match ? parseFloat(match[1]) : undefined; };
			const twoHanded = chunk.match(/"two_handed":\s*(true|false)/);
			triggerSettings[key] = { angle: value('angle'), offset: value('offset'), travel: value('travel'), twoHanded: twoHanded ? twoHanded[1] === 'true' : undefined };
		}
	} catch (error) {
		console.warn('vr_guns.gd: trigger angles not read', error);
	}
}

// The other hand for reference: on a gun the main grip of the other hand, or the support of the
// other hand on a main grip (its own swapped pose, else the game's mirror of it).
function otherPose() {
	const grip = entry(), active = pose();
	if (grip.kind === 'weapon') {
		if (current.pose in MAIN_POSES) {
			if (!grip.poses.secondary || (triggerSettings[current.key] || {}).twoHanded === false) return null;
			return active.hand === 'right' ? grip.poses.secondary : swappedPose(grip, 'secondary', 'right');
		}
		return active.hand === 'left' ? grip.poses.primary : swappedPose(grip, 'primary', 'left');
	}
	if (grip.regions && current.pose.startsWith('pinch')) {
		// Field manual: the turning hand's pinch beside the other hand holding the magazine.
		return swappedPose(grip, 'closed', active.hand === 'right' ? 'left' : 'right');
	}
	if (grip.kind === 'ordnance') {
		if (active.hand === 'left' && current.pose !== 'left') return grip.poses.right;
		if (current.pose === 'left') return swappedPose(grip, grip.poses.remote ? 'remote' : 'pin', 'right');
		if (active.hand === 'right' && current.pose !== 'right') return swappedPose(grip, 'right', 'left');
	}
	return null;
}

// The pose of `name` for the glove of `side`, as the game takes it (vr_grips.gd pose_for).
function swappedPose(grip, name, side) {
	const base = grip.poses[name];
	if (!base) return null;
	if (base.hand === side) return base;
	const own = grip.poses[(SWAPPED[grip.kind] || {})[name]];
	if (own) return own;
	const [axis, plane] = mirrorPlane(grip, name);
	return mirroredPose(base, axis, plane, side);
}

// Where the game mirrors a pose for the other hand (vr_firearm.gd / vr_ordnance.gd grip_pose).
function mirrorPlane(grip, name) {
	const scale = grip.scale ?? 1;
	if (grip.kind === 'weapon') return [0, name === 'slide' && grip.markers && grip.markers.slide_grab ? grip.markers.slide_grab[0] * scale : 0];
	const model = models.get(grip.model);
	const local = (node) => node.getWorldPosition(new THREE.Vector3());
	if (grip.poses.pin) {
		const ring = model && model.root.getObjectByName('RingGrab');
		return [2, name === 'pin' && ring ? local(ring).z : 0];
	}
	const remote = model && model.root.getObjectByName('Remote');
	return [0, name === 'remote' && remote ? local(remote).x : 0];
}

// vr_grips.gd mirrored(): the object's `axis` flips at `plane` and the hand's own X flips.
function mirroredPose(source, axis, plane, side) {
	const flip = new THREE.Vector3(1, 1, 1);
	flip.setComponent(axis, -1);
	const matrix = new THREE.Matrix4().makeScale(flip.x, flip.y, flip.z).multiply(toMatrix(source)).multiply(new THREE.Matrix4().makeScale(-1, 1, 1));
	const at = fromMatrix(matrix);
	at.p[axis] = round6(at.p[axis] + 2 * plane);
	const result = { ...JSON.parse(JSON.stringify(source)), ...at, hand: side, fingers: {} };
	for (const name in source.fingers || {}) result.fingers[name] = mirrorQ(source.fingers[name]);
	return result;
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
	if (grip.kind === 'weapon' && current.pose in MAIN_POSES) return toMatrix(grip[aimKey(MAIN_POSES[current.pose])]);
	return toMatrix(active).multiply(rest.invert());
}

function updateMarkers() {
	markers.clear();
	const grip = entry(), active = pose();
	const controller = controllerMatrix();
	controller.decompose(controllerMarker.position, controllerMarker.quaternion, controllerMarker.scale);
	controllerMarker.visible = $('show-ghost').checked;
	for (const side of ['right', 'left']) ghosts[side].node.visible = false;
	if ($('show-ghost').checked && grip.kind === 'weapon' && active.hand === 'right' && !(current.pose in MAIN_POSES)) {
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
	updateHandBalls();
	scene.updateMatrixWorld(true);
	updateArm();
}

// ---------------------------------------------------------------- arm at a support hand

const FOREARM = new THREE.CylinderGeometry(0.036, 0.026, 1, 16, 1, true).rotateX(Math.PI / 2);
const isSupport = () => !bodyMode && !handsMode && entry() && entry().kind === 'weapon' && current.pose.startsWith('secondary');

// The hand that is seen (vr_hand.gd visible_frame): the glove node turned by its wrist bone.
function visibleHand(glove) {
	glove.node.updateMatrixWorld(true);
	return glove.bones.Wrist.matrixWorld.clone().multiply(glove.wristRest);
}

// The arm of a support pose with the gun aimed level, then the worst of the game's eight test aims.
function solveSupport(all = true) {
	const side = pose().hand, hand = visibleHand(gloves[side]);
	const pistol = (triggerSettings[current.key] || {}).twoHanded === false;
	const result = [];
	for (const [aimName, aim] of all ? AIMS : AIMS.slice(0, 1)) for (const [height, low] of all ? HEIGHTS : HEIGHTS.slice(0, 1)) {
		const gun = gunFrame(aim, low, side, pistol);
		result.push({ ...solveArm(side, gun.clone().multiply(hand)), gun, where: `${aimName}, ${height}` });
	}
	return result;
}

let armTimer = 0;
$('arm-show').addEventListener('click', () => selectPose('secondary'));
function updateArm() {
	clearTimeout(armTimer);
	const box = $('arm-section'), gun = !bodyMode && !handsMode && entry() && entry().kind === 'weapon' && 'secondary' in entry().poses;
	box.style.display = gun ? '' : 'none';
	box.style.borderColor = '';
	$('arm-show').style.display = isSupport() ? 'none' : '';
	$('arm-result').innerHTML = '';
	placeWatch(null);
	if (gun && !isSupport() && pose().hand === 'right' && gloves.left.node.visible) {
		// The other glove shown is the one on the support.
		const held = gunFrame(AIMS[0][1], HEIGHTS[0][1], 'left', (triggerSettings[current.key] || {}).twoHanded === false);
		placeWatch(held.clone().invert().multiply(solveArm('left', held.clone().multiply(visibleHand(gloves.left))).watch));
	}
	if (!isSupport()) return;
	const [level] = solveSupport(false);
	const back = level.gun.clone().invert();
	if (pose().hand === 'left') placeWatch(back.clone().multiply(level.watch));
	const elbow = level.elbow.clone().applyMatrix4(back), wrist = level.wrist.clone().applyMatrix4(back);
	const forearm = new THREE.Mesh(FOREARM, new THREE.MeshStandardMaterial({ color: level.strain < 1.01 ? 0x43a047 : 0xe53935, transparent: true, opacity: 0.55, roughness: 0.8, side: THREE.DoubleSide, depthWrite: false }));
	forearm.position.copy(elbow).lerp(wrist, 0.5);
	forearm.lookAt(elbow);
	forearm.scale.set(1, 1, elbow.distanceTo(wrist));
	markers.add(forearm);
	forearm.updateMatrixWorld(true);
	showArm(level, null);
	// The eight aims take longer: once the hand stands still.
	armTimer = setTimeout(() => { if (isSupport()) showArm(level, solveSupport()); }, 120);
}

function showArm(level, all) {
	const line = (name, at) => `<div style="color:${at.strain < 1.01 ? '#66bb6a' : '#ef5350'}">${name}: dobra ${Math.round(at.flex)}° de 90°, lado ${Math.round(at.side)}° de 35° (${Math.round(at.strain * 100)}% do limite), giro na manga ${Math.round(at.twist)}°</div>`;
	let text = line('Mira reta', level);
	if (all) {
		const worst = all.reduce((a, b) => (b.strain > a.strain ? b : a));
		text += line(`Pior (${worst.where})`, worst) + `<div>${all.filter((at) => at.strain >= 1.01).length} de ${all.length} miras passam do limite</div>`;
	}
	$('arm-result').innerHTML = text;
	$('arm-section').style.borderColor = (all || [level]).some((at) => at.strain >= 1.01) ? '#ef5350' : '#66bb6a';
}

// ---------------------------------------------------------------- gizmo and numbers

function attachGizmo() {
	const mesh = editTarget ? shapeMesh(editTarget) : null;
	if (mesh) { gizmo.attach(mesh); return; }
	if (gizmo.mode === 'scale') setMode('translate');
	if (bodyMode) gizmo.detach(); else gizmo.attach(gloves[pose().hand].node);
}

function storeGizmoTarget() {
	const glove = gloves[pose().hand];
	glove.node.updateMatrix();
	Object.assign(pose(), fromMatrix(glove.node.matrix));
	syncTriggerPose();
	updateMarkers();
	updatePalmStatus();
	setDirty();
}

// The gun hand is the real hand: the right glove stays at its rest on the controller and the
// gun sits in it, so moving the hand on the gun moves the gun in the hand (aim = hand * rest⁻¹).
// The trigger pose shares that placement.
function syncTriggerPose(grip = entry(), from = current.pose) {
	if (grip.kind !== 'weapon' || !(from in MAIN_POSES)) return;
	const side = MAIN_POSES[from];
	const source = grip.poses[from];
	if (!source) return;
	const hand = toMatrix(source);
	grip[aimKey(side)] = fromMatrix(hand.clone().multiply(toMatrix(data.rest[side]).invert()));
	for (const name of mainPoseNames(side)) if (grip.poses[name]) { grip.poses[name].p = [...source.p]; grip.poses[name].q = [...source.q]; }
}

function lockWeaponHands() {
	for (const key in data.grips) {
		const grip = data.grips[key];
		if (grip.kind !== 'weapon') continue;
		for (const side of ['right', 'left']) {
			if (!grip[aimKey(side)]) continue;
			const hand = fromMatrix(toMatrix(grip[aimKey(side)]).multiply(toMatrix(data.rest[side])));
			for (const name of mainPoseNames(side)) if (grip.poses[name]) { grip.poses[name].p = hand.p; grip.poses[name].q = hand.q; }
		}
		syncTriggerFingers(grip);
	}
}

// The trigger pose is the main grip with only the index finger changed: every other bone is
// copied from the main grip.
function syncTriggerFingers(grip = entry()) {
	if (grip.kind !== 'weapon') return;
	for (const side of ['right', 'left']) {
		const [main, pulled] = mainPoseNames(side);
		if (!grip.poses[main] || !grip.poses[pulled]) continue;
		const from = grip.poses[main].fingers || {}, to = grip.poses[pulled].fingers = grip.poses[pulled].fingers || {};
		for (const bone in from) if (!bone.startsWith('Index_')) to[bone] = [...from[bone]];
	}
}

const isTriggerPose = () => entry().kind === 'weapon' && (current.pose === 'trigger' || current.pose === 'trigger_left');

// Fingers the current pose may change (only the index on the trigger pose).
function editableFingers() {
	return isTriggerPose() ? ['Index'] : Object.keys(FINGERS);
}

function target() { return pose(); }

function refreshNumbers() {
	if (bodyMode) return;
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
	if (p === pose() && isTriggerPose()) {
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
	const watchHits = glove.side === 'left' ? watchClips() : [];
	const watchDepth = watchHits.reduce((most, item) => Math.max(most, item.depth), 0);
	return { clipped, reverse, palm, fingers: clipped.length - palm + reverse.length, depth, touching, watch: watchHits, watchDepth };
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
	const points = [...result.clipped.map((item) => item.point), ...result.reverse.map((item) => item.point), ...(result.watch || []).map((item) => item.point)];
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
	if (result.watch && result.watch.length) $('check-result').innerHTML += ` <span class="bad">Relógio atravessa: ${result.watch.length} pontos (máx ${(result.watchDepth * 1000).toFixed(1)} mm).</span>`;
}

function checkCurrent() {
	if (bodyMode) return null;
	const result = check(gloves[pose().hand]);
	showClip(result);
	return summarize(result);
}

function summarize(result) {
	return { palm: result.palm, fingers: result.fingers, depth_mm: round6(result.depth * 1000), touching: [...result.touching].filter((name) => FINGERS[name]),
		watch: (result.watch || []).length, watch_mm: round6((result.watchDepth || 0) * 1000) };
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
		const watchText = row.watch ? ` + relógio ${row.watch}` : '';
		tr.innerHTML = `<td>${data.grips[row.key].label}</td><td>${POSE_NAMES[row.pose] || row.pose}</td><td class="${bad || row.watch ? 'bad' : 'ok'}">${bad ? `${bad} (${row.depth_mm.toFixed(1)} mm)` : 'não'}${watchText}</td><td>${row.touching.length}</td>`;
		tr.onclick = () => select(row.key, row.pose);
		table.appendChild(tr);
	}
}

function updateMarksInList() {}

// ---------------------------------------------------------------- editing commands

function pushUndo() {
	if (handsMode) undoStack.push(JSON.stringify({ key: HANDS, hand: data.hand_collider || null }));
	else if (bodyMode) undoStack.push(JSON.stringify({ key: BODY, zones: data.zones || null }));
	else undoStack.push(JSON.stringify({ key: current.key, pose: current.pose, grip: entry() }));
	if (undoStack.length > 100) undoStack.shift();
}

async function undo() {
	const last = undoStack.pop();
	if (!last) return;
	const state = JSON.parse(last);
	if (state.key === HANDS) {
		if (state.hand) data.hand_collider = state.hand; else delete data.hand_collider;
		await selectHands();
		editShape({ name: 'hand', index: 0 });
		setDirty();
		return;
	}
	if (state.key === BODY) {
		if (state.zones) data.zones = state.zones; else delete data.zones;
		const target = editTarget;
		await selectBody();
		if (target) editShape(target);
		setDirty();
		return;
	}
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
	updatePalmStatus();
	refreshNumbers();
	setDirty();
}

$('save').onclick = save;
$('undo').onclick = undo;
$('mode-translate').onclick = () => setMode('translate');
$('mode-rotate').onclick = () => setMode('rotate');
$('mode-scale').onclick = () => setMode('scale');
$('show-colliders').onchange = buildShapeMeshes;
$('collider-defaults').onclick = createDefaultColliders;
$('show-watch').onchange = updateArm;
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
	// Size (scale) is for the regions only; body zones are not turned.
	if (mode === 'scale' && !editTarget) return;
	if (mode === 'rotate' && bodyMode) return;
	gizmo.setMode(mode);
	$('mode-translate').classList.toggle('on', mode === 'translate');
	$('mode-rotate').classList.toggle('on', mode === 'rotate');
	$('mode-scale').classList.toggle('on', mode === 'scale');
}

function toggleSpace() {
	gizmo.setSpace(gizmo.space === 'local' ? 'world' : 'local');
	$('space').textContent = gizmo.space === 'local' ? 'Eixos: local' : 'Eixos: peça';
}

// The pose a swapped-hand pose stands in for ("primary_left" -> "primary"), or null.
function swappedBase(grip, name) {
	const swapped = SWAPPED[grip.kind] || {};
	for (const base in swapped) if (swapped[base] === name && grip.poses[base]) return base;
	return null;
}

function mirrorFromOther() {
	const grip = entry();
	const active = pose();
	const base = swappedBase(grip, current.pose);
	if (base) {
		// Back to the game's mirror of the other hand's pose (then adjust from there).
		const [axis, plane] = mirrorPlane(grip, base);
		const mirrored = mirroredPose(grip.poses[base], axis, plane, active.hand);
		for (const key of Object.keys(active)) delete active[key];
		Object.assign(active, mirrored);
		syncTriggerPose();
		syncTriggerFingers();
		selectPose(current.pose);
		setDirty();
		return;
	}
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
	if (handsMode) { camera.position.set(0.1, 0.25, 0.55); orbit.target.set(0, -0.03, 0.05); return; }
	if (bodyMode) { camera.position.set(1.4, 0.2, 1.2); orbit.target.set(0, -0.4, 0); return; }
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
	else if (event.key === 't') setMode('scale');
	else if ((event.key === 'Delete' || event.key === 'Backspace') && editTarget && !bodyMode) { event.preventDefault(); removeShape(); }
	else if (event.key === 'Escape' && editTarget) editShape(null);
	else if (event.key === 'x') toggleSpace();
	else if (event.key === 'f') frameView();
});
window.addEventListener('keyup', (event) => held.delete(event.code));

// Click on a collider in the view selects it (a click, not the end of an orbit drag).
let pressAt = null;
renderer.domElement.addEventListener('pointerdown', (event) => { pressAt = [event.clientX, event.clientY]; });
renderer.domElement.addEventListener('pointerup', (event) => {
	if (!pressAt || event.button !== 0 || gizmo.dragging || quad) return;
	const moved = Math.hypot(event.clientX - pressAt[0], event.clientY - pressAt[1]);
	pressAt = null;
	if (moved > 4 || !colliderGroup.visible) return;
	const rect = renderer.domElement.getBoundingClientRect();
	const pointer = new THREE.Vector2(((event.clientX - rect.left) / rect.width) * 2 - 1, -((event.clientY - rect.top) / rect.height) * 2 + 1);
	const raycaster = new THREE.Raycaster();
	raycaster.setFromCamera(pointer, camera);
	const hits = raycaster.intersectObjects(colliderGroup.children, false);
	if (!hits.length) return;
	// Overlapping shapes: the one whose centre is nearest the ray wins (small ones inside big ones).
	let best = hits[0].object, nearest = Infinity;
	for (const hit of hits) {
		const distance = raycaster.ray.distanceToPoint(hit.object.position) / Math.max(hit.object.scale.x, 1e-3);
		if (distance < nearest) { nearest = distance; best = hit.object; }
	}
	editShape({ name: best.userData.name, index: best.userData.index });
});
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
	for (const name of ['aim', 'aim_left']) if (grip[name]) grip[name].p = grip[name].p.map((v) => round6(v * ratio));
	for (const name in grip.colliders || {}) for (const shape of grip.colliders[name]) {
		shape.p = shape.p.map((v) => round6(v * ratio));
		if (shape.r !== undefined) shape.r = round6(shape.r * ratio);
		if (shape.half) shape.half = shape.half.map((v) => round6(v * ratio));
	}
	if (Math.abs(next - 1) < 1e-6) delete grip.scale; else grip.scale = round6(next);
	setDirty();
	select(current.key, current.pose);
}
$('scale').addEventListener('change', () => setScale(parseFloat($('scale').value)));
$('scale-reset').onclick = () => setScale(100);
window.addEventListener('beforeunload', (event) => { if (dirty) { event.preventDefault(); event.returnValue = ''; } });

// ---------------------------------------------------------------- watch on the left sleeve

// The game's wrist watch where it is with Snake's body on: over the left sleeve's cuff
// (vr_body.gd watch_frame, vr_watch.gd wear_on_sleeve), moving with the forearm, in the place round
// the wrist of the gun that the hand supports. Shown so poses keep it out of the gun.
let watch = null;
// vr_watch.gd, read from the game's source: numbers, the strap's tables and each gun's place.
const strap = { rooms: {}, places: {} };
async function readWatch() {
	const source = await fetch('/res/vr_watch.gd').then((r) => (r.ok ? r.text() : ''));
	for (const [, name, value] of source.matchAll(/^const (\w+) := (-?[\d.]+)/gm)) strap[name] = parseFloat(value);
	for (const [, name, x, y] of source.matchAll(/^const (STRAP_MIDDLE|CUFF_MIDDLE) := Vector2\((-?[\d.]+), (-?[\d.]+)\)/gm)) strap[name] = [parseFloat(x), parseFloat(y)];
	for (const [, name, list] of source.matchAll(/^const (\w+)_ROOM: Array\[float\] = \[([^\]]+)\]/gm)) strap.rooms[name] = list.split(',').map(parseFloat);
	const own = source.match(/const GUN_PLACES := \{([^}]+)\}/), turned = source.match(/const TURNED_GUNS := \[([^\]]+)\]/);
	if (own) for (const [, key, part] of own[1].matchAll(/"([^"]+)": Vector2\((-?[\d.]+)/g)) strap.places[key] = parseFloat(part);
	else if (turned) for (const [, key] of turned[1].matchAll(/"([^"]+)"/g)) strap.places[key] = 1;
}

const smoothstep = (from, to, v) => { const x = Math.min(1, Math.max(0, (v - from) / (to - from))); return x * x * (3 - 2 * x); };
// A point of the strap closed round the cuff (vr_watch.gd on_cuff), `part` 0..1 of the way round the wrist.
function onCuff(point, part) {
	const rooms = strap.rooms[part > 0.75 ? 'TURNED' : part > 0.25 ? 'MIDDLE' : 'CUFF'];
	const y = point.y - strap.STRAP_MIDDLE[0], z = point.z - strap.STRAP_MIDDLE[1], length = Math.hypot(y, z);
	const angle = Math.atan2(z, y) / DEG, step = ((angle % 360 + 360) % 360) / 15, at = Math.floor(step), t = step - at;
	const [pre, a, b, post] = [23, 0, 1, 2].map((i) => rooms[(at + i) % 24]);
	const room = 0.5 * (2 * a + (b - pre) * t + (2 * pre - 5 * a + 4 * b - post) * t * t + (3 * a - pre - 3 * b + post) * t * t * t);
	const to = Math.atan2(z, y) - Math.sign(angle) * strap.STRAP_TUCK * (1 - smoothstep(57, 90, Math.abs(angle))) * DEG, reach = length + room * 0.001;
	const free = smoothstep(strap.STRAP_HINGE, strap.STRAP_FREE, Math.abs(angle));
	const cuff = new THREE.Vector3(point.x, strap.CUFF_MIDDLE[0] - strap.TURNED_LIFT * part + Math.cos(to) * reach, strap.CUFF_MIDDLE[1] + Math.sin(to) * reach);
	return point.clone().lerp(cuff, free);
}

function fitStrap(part) {
	if (watch.part === part) return;
	watch.part = part;
	for (const { mesh, points, rigid } of watch.strap) {
		const position = mesh.geometry.attributes.position, into = mesh.matrixWorld.clone().premultiply(watch.holder.matrixWorld.clone().invert()), out = into.clone().invert();
		let move = null;
		if (rigid) {
			// The steel buckle keeps its shape and lies on the strap.
			const middle = new THREE.Box3().setFromArray(points).getCenter(new THREE.Vector3()).applyMatrix4(into), along = new THREE.Vector3(0, 0, 0.004);
			const side = onCuff(middle.clone().add(along), part).sub(onCuff(middle.clone().sub(along), part));
			move = new THREE.Matrix4().makeRotationX(Math.atan2(-side.y, side.z)).multiply(new THREE.Matrix4().makeTranslation(middle.clone().negate()));
			move.premultiply(new THREE.Matrix4().makeTranslation(onCuff(middle, part)));
		}
		for (let i = 0; i < position.count; i++) {
			const point = new THREE.Vector3().fromArray(points, i * 3).applyMatrix4(into);
			position.setXYZ(i, ...(move ? point.applyMatrix4(move) : onCuff(point, part)).applyMatrix4(out));
		}
		position.needsUpdate = true;
		mesh.geometry.computeVertexNormals();
		mesh.geometry.computeBoundingSphere();
	}
}

// `sleeve`: the watch's place on a solved arm (object frame); null: behind a straight wrist.
function placeWatch(sleeve) {
	if (!watch) return;
	watch.holder.visible = watchShown();
	if (!watch.holder.visible) return;
	const part = sleeve ? strap.places[current.key] || 0 : 0, middle = strap.CUFF_MIDDLE;
	const round = new THREE.Matrix4().makeRotationX(strap.TURNED_ANGLE * part * DEG)
		.multiply(new THREE.Matrix4().makeTranslation(0, strap.TURNED_LIFT * part - middle[0], -middle[1])).premultiply(new THREE.Matrix4().makeTranslation(0, middle[0], middle[1]));
	watch.holder.matrix.copy(sleeve || watchBehind(visibleHand(gloves.left))).multiply(round);
	watch.holder.updateMatrixWorld(true);
	fitStrap(part);
}

async function loadWatch() {
	try {
		await readWatch();
		const gltf = await loadGltf('/res/vr_models/items/vr_item_watch.glb');
		const holder = new THREE.Group();
		holder.matrixAutoUpdate = false;
		holder.visible = false;
		const meshes = [];
		gltf.scene.traverse((child) => {
			if (!child.isMesh) return;
			child.material = new THREE.MeshStandardMaterial({ color: 0x2a2c30, roughness: 0.6, metalness: 0.2 });
			meshes.push(child);
		});
		holder.add(gltf.scene);
		scene.add(holder);
		holder.updateMatrixWorld(true);
		const strapMeshes = [];
		for (const mesh of meshes) {
			let name = '';
			for (let node = mesh; node && node !== holder; node = node.parent) name = name || (node.name.match(/^(StrapHoles|StrapBuckle|Keepers|Buckle)/) || [''])[0];
			if (name) strapMeshes.push({ mesh, points: Float32Array.from(mesh.geometry.attributes.position.array), rigid: name === 'Buckle' });
		}
		watch = { holder, meshes, strap: strapMeshes, part: null };
	} catch (error) {
		console.warn('watch model not loaded', error);
	}
}

const watchShown = () => watch && $('show-watch').checked && gloves.left.node.visible;

// Watch points inside the object (a gun pose with the left hand).
function watchClips() {
	if (!watchShown()) return [];
	watch.holder.updateMatrixWorld(true);
	const result = [];
	for (const mesh of watch.meshes) {
		const position = mesh.geometry.attributes.position;
		for (let i = 0; i < position.count; i++) {
			const point = new THREE.Vector3().fromBufferAttribute(position, i).applyMatrix4(mesh.matrixWorld);
			const hit = objectDistance(point);
			if (hit.distance < -CLIP) result.push({ point, depth: -hit.distance });
		}
	}
	return result;
}

// ---------------------------------------------------------------- colliders (grab regions)

// Editable grab regions. Objects: entry "colliders" {name: [shapes]} in the object frame;
// body: data.zones. Shapes: {shape: 'sphere', p, r} or {shape: 'box', p, q, half} (metres).
// The game reads them through vr_grips.gd (colliders / zone) and uses its built-in reach when
// an entry is missing.
const COLLIDER_NAMES = { grip: 'Empunhadura (troca de mão)', support: 'Apoio (duas mãos)', slide: 'Ferrolho / alavanca', well: 'Carregador (encaixe)', scope: 'Luneta (zoom: gatilho da outra mão)',
	pin: 'Argola do pino', take: 'Pegar com a outra mão', hand: 'Mão (bola de toque, vale para tudo)',
	page: 'Folha (virar: na direita avança ou abre; a esquerda é o espelho e volta ou fecha)' };
const COLLIDER_COLORS = { grip: 0xe57373, support: 0x4fc3f7, slide: 0xffb74d, well: 0xba68c8, scope: 0x00a048, pin: 0xffd54f, take: 0x81c784,
	page: 0xc084fc,
	tablet: 0x4fc3f7, backpack: 0xa1887f, face: 0xf06292, mouth: 0xff8a65, face_use: 0xffd54f, chest: 0x81c784, hip_left: 0xba68c8, hip_right: 0x9575cd, pouch: 0xffb74d, hand: 0xffffff };
const BODY = '@body';
const EYE_HEIGHT = 1.70;          // display only: hips sit at height_ratio of the eye height
const NECK_FORWARD = 0.08;        // vr_inventory.gd: the neck frame sits this far behind the eyes
// vr_inventory.gd defaults (ZONE_DEFAULTS / SPHERE_DEFAULTS), real metres from the eyes,
// x right, y up, z back.
// The hand touches a zone with its ball (hand_collider, 4 cm by default); these are the
// game's reaches shrunk by it.
const ZONE_DEFAULTS = {
	tablet: { min: [-0.28, -0.25, 0.1], max: [0.28, 0.16, 0.41] },
	backpack: { min: [-0.36, -0.96, 0.1], max: [0.36, -0.25, 0.41] },
	face: { min: [-0.09, -0.11, -0.16], max: [0.09, 0.1, -0.02] },
	mouth: { p: [0, -0.09, -0.07], r: 0.07 },
	face_use: { p: [0, -0.02, -0.08], r: 0.12 },
	chest: { p: [0, -0.42, -0.1], r: 0.16 },
	hip_left: { p: [-0.21, 0, -0.04], r: 0.12, height_ratio: 0.55 },
	hip_right: { p: [0.21, 0, -0.04], r: 0.12, height_ratio: 0.55 },
	pouch: { p: [0, 0.12, -0.18], r: 0.1, height_ratio: 0.55 },
};
const ZONE_NAMES = { tablet: 'Rádio (tablet atrás da cabeça)', backpack: 'Mochila (costas)', face: 'Rosto (tirar item vestido)', mouth: 'Boca (comer / cigarro)',
	face_use: 'Rosto (vestir / binóculo no olho)', chest: 'Peito (colete)', hip_left: 'Coldre esquerdo (quadril)', hip_right: 'Coldre direito (quadril)',
	pouch: 'Munição (bolsa de carregadores)' };
const NECK_ZONES = new Set(['chest', 'hip_left', 'hip_right', 'pouch']);

let bodyMode = false;
let editTarget = null;            // null: the glove; {name, index}: a shape
const colliderGroup = new THREE.Group();
scene.add(colliderGroup);
const palmDot = new THREE.Mesh(new THREE.SphereGeometry(0.006, 12, 8), new THREE.MeshBasicMaterial({ color: 0xffffff, depthTest: false }));
palmDot.renderOrder = 30;
scene.add(palmDot);
// The hands' touch balls (hand_collider; the left one mirrored): shown, not selectable here.
function makeBall(opacity) {
	const ball = new THREE.Mesh(new THREE.SphereGeometry(1, 24, 16), new THREE.MeshBasicMaterial({ color: 0xffffff, transparent: true, opacity, depthWrite: false }));
	ball.add(new THREE.LineSegments(new THREE.EdgesGeometry(new THREE.SphereGeometry(1, 16, 8)), new THREE.LineBasicMaterial({ color: 0xffffff, transparent: true, opacity: opacity * 3 })));
	ball.visible = false;
	scene.add(ball);
	return ball;
}
const activeBall = makeBall(0.12);
const otherBall = makeBall(0.08);
let mannequin = null;

function colliderNames(grip) {
	// An object that names its own regions (the field manual: page edge, cover edge).
	if (Array.isArray(grip.regions)) return grip.regions;
	if (grip.kind === 'weapon') {
		// One region each: grip (hand swap), support (two hands; not on one-handed guns),
		// slide / charging handle, magazine well. A gun with regions has none of a missing name.
		const names = ['grip'];
		if ((triggerSettings[current.key] || {}).twoHanded !== false) names.push('support');
		if (grip.markers && grip.markers.slide_grab) names.push('slide');
		if (grip.markers && grip.markers.well) names.push('well');
		// The sniper's scope: the free hand on it steps the zoom with its trigger.
		if (scopeNode(grip)) names.push('scope');
		return names;
	}
	if (grip.kind === 'ordnance') return grip.poses.pin ? ['pin'] : [];
	if (grip.kind === 'item') return ['take'];
	return [];
}

// The gun's Scope part (PSG1), or null.
function scopeNode(grip) {
	if (current.key !== 'weapon/psg1') return null;
	const model = models.get(grip.model);
	return (model && model.root.getObjectByName('Scope')) || null;
}

// Palm point of a pose (game: palm_in_controller through the hand's rest).
function palmOf(p) {
	if (!p) return null;
	const local = new THREE.Vector3(...data.palm[p.hand]).applyMatrix4(toMatrix(data.rest[p.hand]).invert());
	return local.applyMatrix4(toMatrix(p));
}

// The game's built-in reach for a region, as shapes (what it does without an entry).
function defaultShapes(grip, name) {
	const scale = grip.scale ?? 1;
	const marker = (key) => grip.markers && grip.markers[key] ? grip.markers[key].map((v) => round6(v * scale)) : null;
	const sphere = (point, r) => (point ? { shape: 'sphere', p: (Array.isArray(point) ? point : point.toArray()).map(round6), r } : null);
	let shapes = [];
	// One shape per region, where that hand's pose puts the palm (else the gun's marker).
	if (name === 'grip') shapes = [sphere(palmOf(grip.poses.primary), 0.07)];
	else if (name === 'support') shapes = [sphere(palmOf(grip.poses.secondary) || marker('support'), 0.1)];
	else if (name === 'slide') shapes = [sphere(palmOf(grip.poses.slide) || marker('slide_grab'), 0.07)];
	else if (name === 'well') shapes = [sphere(marker('well'), 0.08)];
	else if (name === 'scope') {
		// The game's default (vr_firearm _scope_shapes): a box around the whole scope, 1 cm larger.
		const node = scopeNode(grip);
		node.updateWorldMatrix(true, true);
		const box = new THREE.Box3().setFromObject(node, true).expandByScalar(0.01);
		const centre = box.getCenter(new THREE.Vector3());
		const size = box.getSize(new THREE.Vector3());
		shapes = [{ shape: 'box', p: centre.toArray().map(round6), q: [0, 0, 0, 1], half: size.toArray().map((v) => round6(v / 2)) }];
	}
	else if (name === 'pin') {
		const ring = models.get(grip.model).root.getObjectByName('RingGrab');
		shapes = [sphere(ring ? ring.getWorldPosition(new THREE.Vector3()) : marker('ring'), 0.09)];
	} else if (name === 'page') {
		// Field manual (vr_manual.gd default_shapes): the right page / closed cover and a little
		// above it, where the fingers touch the sheet; the left page is its mirror in the game.
		shapes = [{ shape: 'box', p: [0.105, 0.025, 0], q: [0, 0, 0, 1], half: [0.115, 0.035, 0.148] }];
	} else if (name === 'take') {
		const box = new THREE.Box3();
		for (const collider of colliders) box.union(collider.geometry.boundingBox);
		shapes = [sphere(box.isEmpty() ? new THREE.Vector3() : box.getCenter(new THREE.Vector3()), 0.12)];
	}
	return shapes.filter(Boolean);
}

// ---- shape access (objects and body share the panel)

function shapeList(name) {
	if (bodyMode && name !== 'hand') return [zoneShape(name)];
	if (name === 'hand') return [{ shape: 'sphere', p: handTouchLocal('right').toArray().map(round6), r: handReach() }];
	const grip = entry();
	return (grip.colliders && grip.colliders[name]) || [];
}

// A body zone as an editable shape (boxes: min/max -> p/half, no rotation).
function zoneShape(name) {
	const zone = (data.zones && data.zones[name]) || ZONE_DEFAULTS[name];
	if (zone.min) return { shape: 'box', p: zone.min.map((v, i) => round6((v + zone.max[i]) / 2)), half: zone.min.map((v, i) => round6((zone.max[i] - v) / 2)), q: [0, 0, 0, 1] };
	return { shape: 'sphere', p: [...zone.p], r: zone.r, height_ratio: zone.height_ratio };
}

function storeZone(name, shape) {
	data.zones = data.zones || {};
	if (shape.shape === 'box') data.zones[name] = { min: shape.p.map((v, i) => round6(v - shape.half[i])), max: shape.p.map((v, i) => round6(v + shape.half[i])) };
	else {
		data.zones[name] = { p: shape.p.map(round6), r: round6(shape.r) };
		if (shape.height_ratio !== undefined) data.zones[name].height_ratio = round6(shape.height_ratio);
	}
}

// Where a zone's own frame sits in the editor (eyes at the origin, looking down -Z).
function zoneOffset(name, shape) {
	if (name === 'hand') return HAND_CONTROLLER.right.clone();
	const offset = new THREE.Vector3(0, 0, NECK_ZONES.has(name) ? NECK_FORWARD : 0);
	// Height: that share of the eye height, plus p.y (vr_inventory.gd _body_point).
	if (shape.height_ratio !== undefined) offset.y = shape.height_ratio * EYE_HEIGHT - EYE_HEIGHT;
	return offset;
}

const unitSphere = new THREE.SphereGeometry(1, 24, 16);
const unitBox = new THREE.BoxGeometry(1, 1, 1);

function buildShapeMeshes() {
	colliderGroup.clear();
	colliderGroup.visible = $('show-colliders').checked || bodyMode;
	const names = regionNames();
	for (const name of names) {
		shapeList(name).forEach((shape, index) => {
			const selected = editTarget && editTarget.name === name && editTarget.index === index;
			const color = COLLIDER_COLORS[name] || 0xffffff;
			const mesh = new THREE.Mesh(shape.shape === 'box' ? unitBox : unitSphere,
				new THREE.MeshBasicMaterial({ color, transparent: true, opacity: selected ? 0.28 : 0.1, depthWrite: false }));
			mesh.add(new THREE.LineSegments(new THREE.EdgesGeometry(shape.shape === 'box' ? unitBox : new THREE.SphereGeometry(1, 16, 8)),
				new THREE.LineBasicMaterial({ color, transparent: true, opacity: selected ? 0.9 : 0.35 })));
			mesh.position.fromArray(shape.p);
			if (bodyMode) mesh.position.add(zoneOffset(name, shape));
			if (shape.shape === 'box') {
				mesh.quaternion.copy(quat(shape.q || [0, 0, 0, 1]));
				mesh.scale.fromArray(shape.half).multiplyScalar(2);
			} else mesh.scale.setScalar(shape.r);
			mesh.userData = { name, index };
			colliderGroup.add(mesh);
		});
	}
	updatePalmStatus();
}

function shapeMesh(target) {
	return colliderGroup.children.find((mesh) => mesh.userData.name === target.name && mesh.userData.index === target.index) || null;
}

// vr_grips.gd depth(): < 1 inside.
// The hand's touch ball (vr_grips.json "hand_collider", vr_grips.gd hand_reach / hand_touch):
// a region is touched when this ball touches it. Its centre is given for the right hand in the
// controller frame (the left hand is the mirror); without it, the glove's palm.
const HAND_REACH = 0.04;
function handReach() { return (data.hand_collider && data.hand_collider.r) || HAND_REACH; }
function handTouchLocal(side) {
	const p = data.hand_collider && data.hand_collider.p;
	if (!p) return new THREE.Vector3(...data.palm[side]);
	return new THREE.Vector3(side === 'left' ? -p[0] : p[0], p[1], p[2]);
}
// Hand pose (object frame) -> the controller's frame in the object.
function controllerOf(p) { return toMatrix(p).multiply(toMatrix(data.rest[p.hand]).invert()); }
// The touch ball's centre for a pose, in the object frame.
function touchOf(p) { return p ? handTouchLocal(p.hand).applyMatrix4(controllerOf(p)) : null; }
function handShape() {
	const at = touchOf(pose());
	return at ? { shape: 'sphere', p: at.toArray().map(round6), r: handReach() } : null;
}
// The ball moved / resized in the view: back to the controller frame, as the right hand.
// The ball as edited in "Mãos": right hand, controller frame.
function storeHand(shape) {
	data.hand_collider = { p: shape.p.map(round6), r: round6(Math.max(0.005, shape.r)) };
	placeHandsView();
}
// Regions drawn and listed: the hand's ball first, then the object's own.
function regionNames() {
	if (handsMode) return ['hand'];
	if (bodyMode) return Object.keys(ZONE_DEFAULTS);
	return colliderNames(entry());
}

// The touch balls on the gloves of an object's pose (read-only here: edited in "Mãos"); they
// follow the hand as it moves or turns.
function updateHandBalls() {
	const on = colliderGroup.visible && !bodyMode && current.key && pose();
	activeBall.visible = !!on;
	otherBall.visible = false;
	if (!on) return;
	activeBall.position.copy(touchOf(pose()));
	activeBall.scale.setScalar(handReach());
	const other = $('show-other').checked ? otherPose() : null;
	if (other) { otherBall.visible = true; otherBall.position.copy(touchOf(other)); otherBall.scale.setScalar(handReach()); }
}

function shapeDepth(shapes, point, reach = handReach()) {
	let best = Infinity;
	for (const shape of shapes) {
		const centre = new THREE.Vector3(...shape.p);
		if (shape.shape === 'box') {
			const local = point.clone().sub(centre).applyQuaternion(quat(shape.q || [0, 0, 0, 1]).invert());
			if (reach > 0) {
				// Exact ball-vs-box: the box point nearest the palm.
				const half = new THREE.Vector3(...shape.half);
				best = Math.min(best, local.distanceTo(local.clone().clamp(half.clone().negate(), half)) / reach);
				continue;
			}
			let ratio = 0;
			for (let axis = 0; axis < 3; axis++) ratio = Math.max(ratio, Math.abs(local.getComponent(axis)) / Math.max(shape.half[axis], 1e-4));
			best = Math.min(best, ratio);
		} else if (reach > 0) best = Math.min(best, Math.max(point.distanceTo(centre) - shape.r, 0) / reach);
		else best = Math.min(best, point.distanceTo(centre) / Math.max(shape.r, 1e-4));
	}
	return best;
}

// The palm of the glove being edited, and which regions it is in (as the game tests it).
function updatePalmStatus() {
	palmDot.visible = false;
	updateHandBalls();
	if (bodyMode || !current.key || !pose()) { $('palm-status').textContent = ''; return; }
	const palm = touchOf(pose());
	palmDot.position.copy(palm);
	palmDot.visible = colliderGroup.visible;
	const touched = colliderNames(entry()).filter((name) => {
		const shapes = shapeList(name);
		return shapes.length && shapeDepth(shapes, palm) < 1;
	});
	// Game (vr_firearm _region_at): of the grab regions touched, the nearest centre wins.
	const centreDistance = (name) => Math.min(...shapeList(name).map((shape) => palm.distanceTo(new THREE.Vector3(...shape.p))));
	const contest = touched.filter((name) => ['slide', 'grip', 'support', 'scope'].includes(name)).sort((a, b) => centreDistance(a) - centreDistance(b));
	const wins = contest.length > 1 ? ` Pega: ${COLLIDER_NAMES[contest[0]]} (centro mais próximo).` : '';
	$('palm-status').textContent = `A bola da mão (branca, raio ${(handReach() * 100).toFixed(1)} cm) nesta pose toca: ${touched.map((name) => COLLIDER_NAMES[name]).join(', ') || 'nenhum colisor'}.${wins}`;
}

// ---- panel

function buildColliderPanel() {
	const box = $('collider-list');
	box.innerHTML = '';
	const names = regionNames();
	$('collider-section').style.display = names.length ? '' : 'none';
	$('collider-defaults').style.display = bodyMode ? 'none' : '';
	for (const name of names) {
		const row = document.createElement('div');
		row.className = 'row';
		const label = document.createElement('span');
		label.style.color = '#' + (COLLIDER_COLORS[name] || 0xffffff).toString(16).padStart(6, '0');
		label.textContent = (bodyMode && name !== 'hand' ? ZONE_NAMES : COLLIDER_NAMES)[name];
		row.appendChild(label);
		const shapes = shapeList(name);
		if (!bodyMode && !shapes.length) {
			const hint = document.createElement('span');
			hint.className = 'hint';
			hint.textContent = '(sem forma: a peça não tem esta região)';
			row.appendChild(hint);
		}
		shapes.forEach((shape, index) => {
			const button = document.createElement('button');
			const on = editTarget && editTarget.name === name && editTarget.index === index;
			button.className = 'tool' + (on ? ' on' : '');
			button.textContent = bodyMode ? 'editar' : `${shape.shape === 'box' ? 'caixa' : 'esfera'} ${index + 1}`;
			button.onclick = () => editShape(on ? null : { name, index });
			row.appendChild(button);
		});
		if (!bodyMode && !shapes.length) {
			// One shape per region: offered again once it was deleted.
			for (const [kind, text] of [['sphere', '+ esfera'], ['box', '+ caixa']]) {
				const add = document.createElement('button');
				add.className = 'tool';
				add.textContent = text;
				add.onclick = () => addShape(name, kind);
				row.appendChild(add);
			}
		}
		box.appendChild(row);
	}
	buildShapeFields();
}

function buildShapeFields() {
	const box = $('shape-edit');
	box.innerHTML = '';
	if (!editTarget) return;
	const shape = shapeList(editTarget.name)[editTarget.index];
	if (!shape) { editTarget = null; return; }
	const field = (label, values, step, onChange) => {
		const row = document.createElement('div');
		row.className = 'row';
		row.innerHTML = `<label>${label}</label>`;
		values.forEach((value, axis) => {
			const input = document.createElement('input');
			input.type = 'number'; input.step = step; input.value = value;
			input.addEventListener('change', () => { pushUndo(); onChange(axis, parseFloat(input.value)); commitShape(shape); });
			row.appendChild(input);
		});
		box.appendChild(row);
	};
	const cm = (v) => (v * 100).toFixed(1);
	if (bodyMode && shape.height_ratio !== undefined) {
		field('Posição (cm) x, z', [cm(shape.p[0]), cm(shape.p[2])], 0.5, (axis, v) => { shape.p[axis === 0 ? 0 : 2] = v / 100; });
		field('Altura (% dos olhos)', [(shape.height_ratio * 100).toFixed(1)], 0.5, (_, v) => { shape.height_ratio = v / 100; });
	} else field('Posição (cm)', shape.p.map(cm), 0.5, (axis, v) => { shape.p[axis] = v / 100; });
	if (shape.shape === 'box') {
		field('Meia medida (cm)', shape.half.map(cm), 0.5, (axis, v) => { shape.half[axis] = Math.max(0.001, v / 100); });
		if (!bodyMode) {
			const euler = new THREE.Euler().setFromQuaternion(quat(shape.q || [0, 0, 0, 1]), 'YXZ');
			field('Giro (°)', [euler.x, euler.y, euler.z].map((v) => (v / DEG).toFixed(1)), 1, (axis, v) => {
				const next = new THREE.Euler().setFromQuaternion(quat(shape.q || [0, 0, 0, 1]), 'YXZ');
				next[['x', 'y', 'z'][axis]] = v * DEG;
				shape.q = qArray(new THREE.Quaternion().setFromEuler(next));
			});
		}
	} else field('Raio (cm)', [cm(shape.r)], 0.5, (_, v) => { shape.r = Math.max(0.001, v / 100); });
	const row = document.createElement('div');
	row.className = 'row';
	if (editTarget.name === 'hand') {
		const reset = document.createElement('button');
		reset.className = 'tool';
		reset.textContent = 'Voltar à palma da luva (4 cm)';
		reset.onclick = () => { pushUndo(); delete data.hand_collider; setDirty(); placeHandsView(); buildColliderPanel(); buildShapeMeshes(); attachGizmo(); };
		row.appendChild(reset);
	} else if (!bodyMode) {
		const remove = document.createElement('button');
		remove.className = 'tool';
		remove.textContent = 'Remover forma';
		remove.onclick = () => removeShape();
		row.appendChild(remove);
	} else {
		const reset = document.createElement('button');
		reset.className = 'tool';
		reset.textContent = 'Voltar ao padrão';
		reset.onclick = () => { pushUndo(); delete data.zones[editTarget.name]; setDirty(); buildColliderPanel(); buildShapeMeshes(); attachGizmo(); };
		row.appendChild(reset);
	}
	const done = document.createElement('button');
	done.className = 'tool';
	done.textContent = bodyMode ? 'Fechar' : 'Voltar a editar a mão';
	done.onclick = () => editShape(null);
	row.appendChild(done);
	box.appendChild(row);
}

// A shape changed (numbers or gizmo): store it, redraw.
function commitShape(shape, rebuildFields = true) {
	if (editTarget.name === 'hand') storeHand(shape);
	else if (bodyMode) storeZone(editTarget.name, shape);
	setDirty();
	buildShapeMeshes();
	attachGizmo();
	if (rebuildFields) buildShapeFields();
}

function editShape(target) {
	editTarget = target;
	if (target && gizmo.mode === 'rotate' && bodyMode) setMode('translate');
	buildColliderPanel();
	buildShapeMeshes();
	attachGizmo();
}

function addShape(name, kind) {
	pushUndo();
	const grip = entry();
	grip.colliders = grip.colliders || {};
	if (!grip.colliders[name]) grip.colliders[name] = [];
	const base = grip.colliders[name][0] || defaultShapes(grip, name)[0] || { p: [0, 0, 0] };
	grip.colliders[name].push(kind === 'box' ? { shape: 'box', p: [...base.p], q: [0, 0, 0, 1], half: [0.04, 0.04, 0.04] } : { shape: 'sphere', p: [...base.p], r: 0.06 });
	setDirty();
	editShape({ name, index: grip.colliders[name].length - 1 });
}

function removeShape() {
	if (bodyMode) return;
	pushUndo();
	const grip = entry();
	grip.colliders[editTarget.name].splice(editTarget.index, 1);
	setDirty();
	editShape(null);
}

// The built-in reach as shapes for the regions that have none; true when any was added
// (saving then writes them: they match what the game does without them).
function fillDefaultColliders(grip) {
	let added = false;
	for (const name of colliderNames(grip)) {
		if (grip.colliders && name in grip.colliders) continue;
		const shapes = defaultShapes(grip, name);
		if (!shapes.length) continue;
		grip.colliders = grip.colliders || {};
		grip.colliders[name] = shapes;
		added = true;
	}
	return added;
}

// Writes the game's built-in reach as editable shapes (regions that have none yet).
function createDefaultColliders() {
	pushUndo();
	const grip = entry();
	delete grip.colliders;
	fillDefaultColliders(grip);
	setDirty();
	editShape(null);
}

// Gizmo moved / turned / scaled a shape.
function storeShapeFromMesh() {
	const mesh = shapeMesh(editTarget);
	if (!mesh) return;
	const shape = shapeList(editTarget.name)[editTarget.index];
	const at = mesh.position.clone();
	if (bodyMode) at.sub(zoneOffset(editTarget.name, shape));
	if (bodyMode && shape.height_ratio !== undefined) {
		shape.height_ratio = round6((mesh.position.y - shape.p[1] + EYE_HEIGHT) / EYE_HEIGHT);
		shape.p = [round6(at.x), shape.p[1], round6(at.z)];
	} else shape.p = at.toArray().map(round6);
	if (shape.shape === 'box') {
		if (!bodyMode) shape.q = qArray(mesh.quaternion);
		shape.half = mesh.scale.toArray().map((v) => round6(Math.max(0.001, Math.abs(v) / 2)));
	} else {
		// Uniform: the axis the gizmo moved most decides.
		const scale = mesh.scale.toArray();
		shape.r = round6(Math.max(0.001, scale.reduce((a, b) => (Math.abs(b - shape.r) > Math.abs(a - shape.r) ? b : a), shape.r)));
		mesh.scale.setScalar(shape.r);
	}
	if (editTarget.name === 'hand') storeHand(shape);
	else if (bodyMode) storeZone(editTarget.name, shape);
	setDirty();
	updatePalmStatus();
}

// ---------------------------------------------------------------- body zones

function buildMannequin() {
	const group = new THREE.Group();
	const material = new THREE.MeshStandardMaterial({ color: 0x8a949e, roughness: 0.8, transparent: true, opacity: 0.55 });
	const add = (geometry, x, y, z) => { const mesh = new THREE.Mesh(geometry, material); mesh.position.set(x, y, z); group.add(mesh); return mesh; };
	add(new THREE.SphereGeometry(0.1, 24, 16), 0, 0.02, 0.07).scale.set(0.8, 1.1, 1.0);
	add(new THREE.CylinderGeometry(0.05, 0.055, 0.12, 16), 0, -0.14, 0.09);
	add(new THREE.BoxGeometry(0.38, 0.55, 0.22), 0, -0.47, 0.09);
	add(new THREE.BoxGeometry(0.34, 0.2, 0.22), 0, -0.84, 0.09);
	for (const x of [-0.23, 0.23]) add(new THREE.CylinderGeometry(0.04, 0.035, 0.6, 12), x, -0.52, 0.09);
	for (const x of [-0.1, 0.1]) add(new THREE.CylinderGeometry(0.06, 0.045, 0.75, 12), x, -1.3, 0.09);
	// Eyes and where the body faces.
	const eyes = new THREE.Mesh(new THREE.BoxGeometry(0.1, 0.02, 0.01), new THREE.MeshBasicMaterial({ color: 0x7fb0ff }));
	eyes.position.set(0, 0, -0.005);
	group.add(eyes);
	group.add(new THREE.ArrowHelper(new THREE.Vector3(0, 0, -1), new THREE.Vector3(0, -0.47, -0.05), 0.25, 0x7fb0ff));
	group.userData.handBalls = [-0.23, 0.23].map((x) => {
		const ball = new THREE.Mesh(new THREE.SphereGeometry(1, 20, 12), new THREE.MeshBasicMaterial({ color: 0xffffff, transparent: true, opacity: 0.35, depthWrite: false }));
		ball.position.set(x, -0.86, 0.09);
		group.add(ball);
		return ball;
	});
	return group;
}

async function selectBody() {
	if (handsMode) leaveBody();
	bodyMode = true;
	current.key = BODY;
	editTarget = null;
	for (const button of document.querySelectorAll('#list button')) button.classList.toggle('active', button.dataset.key === BODY);
	if (objectRoot) { scene.remove(objectRoot); objectRoot = null; }
	colliders = [];
	for (const side of ['right', 'left']) { gloves[side].node.visible = false; ghosts[side].node.visible = false; }
	controllerMarker.visible = false;
	markers.clear();
	showClip(null);
	if (!mannequin) mannequin = buildMannequin();
	// The hands' touch balls at the mannequin's hands (size only, not where hands go).
	for (const ball of mannequin.userData.handBalls) ball.scale.setScalar(handReach());
	scene.add(mannequin);
	grid.position.y = -EYE_HEIGHT;
	$('title').textContent = 'Zonas do corpo';
	$('poses').innerHTML = '<p class="hint">Medidas em metros reais a partir dos olhos (o boneco tem os olhos a 1,70 m), viradas para onde o tronco olha; rosto e boca seguem a cabeça. Mantenha a base do rádio na mesma altura do topo da mochila para não sobrar um vão entre os dois. A mão pega uma zona quando a bola dela (branca, raio ' + (handReach() * 100).toFixed(1) + ' cm; ajuste em qualquer arma ou item, região Mão) toca a zona; as duas bolas brancas mostram esse tamanho. Coldres e munição ficam numa fração da altura dos olhos.</p>';
	$('hand-panel').style.display = 'none';
	updateArm();
	$('hud').textContent = 'Zonas do corpo · clique em editar e arraste (G mover, T tamanho)';
	buildColliderPanel();
	buildShapeMeshes();
	attachGizmo();
	camera.position.set(1.4, 0.2, 1.2);
	orbit.target.set(0, -0.4, 0);
}

function leaveBody() {
	if (!bodyMode) return;
	bodyMode = false;
	handsMode = false;
	editTarget = null;
	if (mannequin) scene.remove(mannequin);
	handsBall.visible = false;
	controllerMarker.visible = true;
	grid.position.y = -0.25;
	$('hand-panel').style.display = '';
}

// ---------------------------------------------------------------- hands

// "Mãos": both gloves at rest on their controllers (controller axes at HAND_CONTROLLER), the
// right hand's touch ball editable (controller frame), the left one its mirror.
const HANDS = '@hands';
const HAND_CONTROLLER = { right: new THREE.Vector3(0.1, 0, 0), left: new THREE.Vector3(-0.1, 0, 0) };
let handsMode = false;
const handsBall = makeBall(0.12);

function placeHandsView() {
	if (!handsMode) return;
	for (const side of ['right', 'left']) {
		const at = new THREE.Matrix4().makeTranslation(HAND_CONTROLLER[side]).multiply(toMatrix(data.rest[side]));
		applyPose(gloves[side], { ...fromMatrix(at), hand: side });
		gloves[side].node.visible = true;
		gloves[side].material.opacity = side === 'right' ? 1.0 : 0.6;
	}
	handsBall.visible = true;
	handsBall.position.copy(handTouchLocal('left').add(HAND_CONTROLLER.left));
	handsBall.scale.setScalar(handReach());
	markers.clear();
	for (const side of ['right', 'left']) {
		const axes = new THREE.AxesHelper(0.05);
		axes.position.copy(HAND_CONTROLLER[side]);
		markers.add(axes);
	}
}

async function selectHands() {
	leaveBody();
	bodyMode = true;
	handsMode = true;
	current.key = HANDS;
	editTarget = null;
	for (const button of document.querySelectorAll('#list button')) button.classList.toggle('active', button.dataset.key === HANDS);
	if (objectRoot) { scene.remove(objectRoot); objectRoot = null; }
	colliders = [];
	for (const side of ['right', 'left']) ghosts[side].node.visible = false;
	controllerMarker.visible = false;
	showClip(null);
	grid.position.y = -0.25;
	$('title').textContent = 'Mãos';
	$('poses').innerHTML = '<p class="hint">A bola branca é o que o jogo usa para tocar em tudo (armas, itens, zonas do corpo). Ajuste na mão direita (G mover, T tamanho, ou os números, em cm a partir do controle); a esquerda recebe o espelho. Os eixos marcam o controle de cada mão.</p>';
	$('hand-panel').style.display = 'none';
	updateArm();
	$('hud').textContent = 'Mãos · clique na bola da mão direita ou em editar';
	placeHandsView();
	buildColliderPanel();
	buildShapeMeshes();
	editShape({ name: 'hand', index: 0 });
	frameView();
}

// ---------------------------------------------------------------- start

async function start() {
	resize();
	frame();
	[data, handPoses] = await Promise.all([fetch('/api/grips').then((r) => r.json()), fetch('/hand_poses.json').then((r) => r.json()), loadTriggerAngles()]);
	for (const side of ['right', 'left']) {
		gloves[side] = await loadGlove(side, false);
		ghosts[side] = await loadGlove(side, true);
	}
	await loadWatch();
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
	solveSupport, get watch() { return watch; }, selectBody, editShape, createDefaultColliders, addSwappedPoses, shapeDepth, palmOf, touchOf, otherPose, get otherBall() { return otherBall; }, get activeBall() { return activeBall; }, get editTarget() { return editTarget; },
	camera, orbit, current, setQuad, placeQuadCameras, gloves, scene, models, skin, THREE,
};

start().catch((error) => { status('Erro: ' + error.message); console.error(error); });
