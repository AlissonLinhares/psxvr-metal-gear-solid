"""Checks the built M60 model (vr_gun_m60.glb from weapons/m60.py).

Run (headless Blender):
  blender -b --factory-startup --python tests/m60_glb_test.py -- <vr_gun_m60.glb> [<reference rifle .glb> ...]

- imports the .glb into Blender and finds every named part and marker the game integration uses,
  and that there is no carrying handle, bipod or tripod;
- overall length (static parts) is the real M60's 1105 mm (1.05..1.15 m);
- the Trigger pivot sits where the other rifles keep theirs (within 2.5 cm of each reference .glb's
  Trigger, e.g. vr_gun_psg1.glb / vr_gun_famas.glb), so the rifle hand poses fit;
- the glTF has the fire_cycle, trigger_pull and idle animations, fire_cycle lasts 0.1 s;
- fire_cycle loops seamlessly: at its last key every belt element stands exactly where the next one
  stood at its first key (the belt moved one link), so the visible belt is identical at both ends;
  the ejected Case and Link are hidden inside the receiver at both ends; the bolt is back where it
  started; every belt element really has one key per frame in the exported glb; the Case is still
  in sight >= 0.12 m from the Ejection marker at its last key out of the receiver (it never vanishes
  while still at the port); the Charging_Handle is not moved by fire_cycle;
- the charging handle is full size: >= 30 mm in at least one direction and standing >= 30 mm out of
  the receiver's right side; the ChargingGrab marker exists inside its grip; the charge animation
  (0.6 s) moves the Charging_Handle >= 0.12 m straight back and home again and carries the Bolt back;
- triangle budget: <= 24000 triangles of mesh data in the glb and <= 28000 drawn (belt copies included).
Prints M60_TEST PASS or M60_TEST FAIL (and exits 1) on the last line.
"""
import json
import math
import struct
import sys

import bpy

args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
GLB, REFERENCES = args[0], args[1:]
failures = []


def check(condition, message):
    if not condition:
        failures.append(message)
        print("FAIL:", message)


def read_glb(path):
    with open(path, "rb") as handle:
        data = handle.read()
    magic, _, _ = struct.unpack_from("<III", data, 0)
    assert magic == 0x46546C67, "not a glb"
    offset, doc, binary = 12, None, b""
    while offset < len(data):
        length, kind = struct.unpack_from("<II", data, offset)
        chunk = data[offset + 8:offset + 8 + length]
        if kind == 0x4E4F534A:
            doc = json.loads(chunk)
        elif kind == 0x004E4942:
            binary = chunk
        offset += 8 + length
    return doc, binary


COMPONENTS = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}


def accessor(doc, binary, index):
    acc = doc["accessors"][index]
    view = doc["bufferViews"][acc["bufferView"]]
    count, width = acc["count"], COMPONENTS[acc["type"]]
    assert acc["componentType"] == 5126, "expected float accessors"
    stride = view.get("byteStride", 4 * width)
    start = view.get("byteOffset", 0) + acc.get("byteOffset", 0)
    return [struct.unpack_from(f"<{width}f", binary, start + i * stride) for i in range(count)]


def node_named(doc, name):
    return next((i for i, n in enumerate(doc["nodes"]) if n.get("name") == name), None)


def first_last(doc, binary, animation, node, path):
    """Values of a channel at the first and last key (None if not animated)."""
    for channel in animation["channels"]:
        target = channel["target"]
        if target.get("node") == node and target["path"] == path:
            sampler = animation["samplers"][channel["sampler"]]
            times = accessor(doc, binary, sampler["input"])
            values = accessor(doc, binary, sampler["output"])
            if sampler.get("interpolation") == "CUBICSPLINE":
                values = values[1::3]
            return times, values[0], values[-1]
    return None


def channel(doc, binary, animation, node, path):
    """(times, values) of a channel, or None."""
    for c in animation["channels"]:
        if c["target"].get("node") == node and c["target"]["path"] == path:
            sampler = animation["samplers"][c["sampler"]]
            values = accessor(doc, binary, sampler["output"])
            if sampler.get("interpolation") == "CUBICSPLINE":
                values = values[1::3]
            return [t[0] for t in accessor(doc, binary, sampler["input"])], values
    return None


def node_world(doc, node):
    """Translation of a node in the root's space (translations only: the M60 has no rotated parents)."""
    parents = {child: i for i, n in enumerate(doc["nodes"]) for child in n.get("children", [])}
    total = [0.0, 0.0, 0.0]
    while node is not None:
        t = doc["nodes"][node].get("translation", [0, 0, 0])
        total = [a + b for a, b in zip(total, t)]
        node = parents.get(node)
    return total


def close(a, b, tol):
    return all(abs(x - y) <= tol for x, y in zip(a, b))


def same_rotation(a, b, tol=1e-3):
    return abs(sum(x * y for x, y in zip(a, b))) >= 1.0 - tol


# ---------------------------------------------------------------- objects in Blender
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=GLB)
names = {obj.name for obj in bpy.data.objects}
REQUIRED = ["Receiver", "Stock", "Handguard", "Barrel", "AmmoBox", "FeedCover", "Charging_Handle", "Bolt", "Trigger",
            "Safety", "Case", "Link", "Muzzle", "Support", "Ejection", "LinkEjection", "FeedTray", "ChargingGrab"]
for name in REQUIRED:
    check(name in names, f"missing object {name}")
links = sorted(n for n in names if n.startswith("Belt_Link_"))
rounds = sorted(n for n in names if n.startswith("Round_"))
check(len(links) >= 10 and len(links) == len(rounds), f"belt elements: {len(links)} links, {len(rounds)} rounds")
for name in ("MagWell", "Magazine"):
    check(name not in names, f"{name} must not exist (belt fed, no reload)")
# The user wants no carrying handle (nor its barrel ring), no bipod and no tripod.
for name in names:
    check(not any(word in name for word in ("CarryHandle", "Bipod", "Tripod")), f"{name} must not exist (no carrying handle/bipod/tripod)")
for rnd in rounds:
    obj = bpy.data.objects[rnd]
    check(obj.parent is not None and obj.parent.name == "Belt_Link_" + rnd[6:], f"{rnd} is not a child of its link")

STATIC = ("Receiver", "Stock", "Handguard", "Barrel", "AmmoBox", "FeedCover")
bpy.context.view_layer.update()
ys = []
for name in STATIC:
    obj = bpy.data.objects.get(name)
    if obj:
        ys += [(obj.matrix_world @ __import__("mathutils").Vector(c)).y for c in obj.bound_box]
length = max(ys) - min(ys) if ys else 0.0
print(f"LENGTH {length:.4f} m")
check(1.05 <= length <= 1.15, f"overall length {length:.4f} m outside 1.05..1.15")

# Charging handle: real size, standing out of the right side; ChargingGrab inside its grip.
Vec = __import__("mathutils").Vector
handle = bpy.data.objects.get("Charging_Handle")
receiver = bpy.data.objects.get("Receiver")
grab = bpy.data.objects.get("ChargingGrab")
if handle and receiver:
    corners = [handle.matrix_world @ Vec(c) for c in handle.bound_box]
    lo = Vec([min(p[i] for p in corners) for i in range(3)])
    hi = Vec([max(p[i] for p in corners) for i in range(3)])
    size = hi - lo
    face = max((receiver.matrix_world @ Vec(c)).x for c in receiver.bound_box)
    stand_out = hi.x - face
    print(f"CHARGING_HANDLE size {size.x * 1000:.1f} x {size.y * 1000:.1f} x {size.z * 1000:.1f} mm, "
          f"stands {stand_out * 1000:.1f} mm out of the receiver (right face {face * 1000:.1f} mm)")
    check(max(size) >= 0.030, f"Charging_Handle too small: {size}")
    check(stand_out >= 0.030, f"Charging_Handle stands only {stand_out * 1000:.1f} mm out of the receiver")
    check(hi.x > 0, "Charging_Handle is not on the right side")
    if grab:
        at = grab.matrix_world.translation
        inside = all(lo[i] - 1e-4 <= at[i] <= hi[i] + 1e-4 for i in range(3))
        check(inside and at.x > face + 0.020, f"ChargingGrab {tuple(at)} not in the handle's grip")

# ---------------------------------------------------------------- nodes and animations from the glTF
doc, binary = read_glb(GLB)
trigger = node_named(doc, "Trigger")
trigger_at = doc["nodes"][trigger].get("translation", [0, 0, 0]) if trigger is not None else None
print("TRIGGER godot", trigger_at)
for ref in REFERENCES:
    ref_doc, _ = read_glb(ref)
    ref_trigger = node_named(ref_doc, "Trigger")
    ref_at = ref_doc["nodes"][ref_trigger].get("translation", [0, 0, 0])
    distance = math.dist(trigger_at, ref_at) if trigger_at else 99.0
    print(f"TRIGGER vs {ref.replace(chr(92), '/').split('/')[-1]}: {ref_at} distance {distance:.4f} m")
    check(distance <= 0.025, f"Trigger {distance:.3f} m away from {ref}")

animations = {a.get("name"): a for a in doc.get("animations", [])}
print("ANIMATIONS", sorted(animations))
for name in ("fire_cycle", "trigger_pull", "idle", "charge"):
    check(name in animations, f"missing animation {name}")

fire = animations.get("fire_cycle")
if fire:
    belt_nodes = [node_named(doc, n) for n in links]
    starts, ends = [], []
    for name, node in zip(links, belt_nodes):
        t = first_last(doc, binary, fire, node, "translation")
        r = first_last(doc, binary, fire, node, "rotation")
        check(t is not None and r is not None, f"{name} not animated by fire_cycle")
        if t and r:
            starts.append((t[1], r[1]))
            ends.append((t[2], r[2]))
            duration = t[0][-1][0] - t[0][0][0]
    print(f"FIRE_CYCLE duration {duration:.4f} s")
    check(abs(duration - 0.1) < 0.006, f"fire_cycle lasts {duration:.4f} s, expected 0.1")
    moved = 0
    for k in range(1, len(starts)):
        same = close(ends[k][0], starts[k - 1][0], 1e-4) and same_rotation(ends[k][1], starts[k - 1][1])
        check(same, f"Belt_Link_{k:02d} ends at {ends[k][0]} but Belt_Link_{k - 1:02d} started at {starts[k - 1][0]}")
        moved += math.dist(ends[k][0], starts[k][0])
    pitch = moved / max(1, len(starts) - 1)
    # The real exported keys: one per frame (25), and each element moves smoothly by one link.
    for name, node in zip(links, belt_nodes):
        ch = channel(doc, binary, fire, node, "translation")
        if ch:
            times, values = ch
            step = math.dist(values[0], values[-1])
            path_len = sum(math.dist(a, b) for a, b in zip(values, values[1:]))
            if name in (links[0], links[1], links[len(links) // 2], links[-1]):
                print(f"BELT {name}: {len(times)} keys {times[0]:.4f}..{times[-1]:.4f} s, start->end {step * 1000:.1f} mm, path {path_len * 1000:.1f} mm")
            check(len(times) >= 20, f"{name} has only {len(times)} exported fire_cycle keys")
            check(path_len < 0.030, f"{name} wanders {path_len:.3f} m in one shot")
    print(f"BELT moves one link per shot: mean step {pitch * 1000:.1f} mm")
    check(0.010 <= pitch <= 0.018, f"belt step {pitch:.4f} m is not one M13 link")
    # Endpoints of the belt are hidden: the first element ends inside the receiver, the last
    # starts inside the pouch (checked by the geometry: inside the receiver / below the lid).
    first_end = ends[0][0]
    check(abs(first_end[0]) < 0.0118, f"Belt_Link_00 ends visibly outside the receiver at {first_end}")
    box = bpy.data.objects.get("AmmoBox")
    last_start = starts[-1][0]
    lid_top = None
    if box:
        lid_top = max((box.matrix_world @ __import__("mathutils").Vector(c)).z for c in box.bound_box)
    # glTF y (up) -> compare with the pouch top in Blender z (same axis).
    check(lid_top is not None and last_start[1] < lid_top - 0.010, f"last belt element starts above the pouch lid: {last_start} vs {lid_top}")
    # Ejected Case and Link: hidden inside the receiver's solid middle (|x| < 11.8 mm, under the
    # cover) at both loop ends, never scaled to 0 (Godot cannot decompose a zero basis), and
    # thrown out to the right during the cycle.
    for name in ("Case", "Link"):
        node = node_named(doc, name)
        rest_scale = doc["nodes"][node].get("scale", [1, 1, 1])
        check(min(map(abs, rest_scale)) > 0.5, f"{name} rest scale {rest_scale} (zero scale breaks Godot)")
        t = first_last(doc, binary, fire, node, "translation")
        check(t is not None, f"{name} not animated by fire_cycle")
        if t:
            for label, at in (("start", t[1]), ("end", t[2])):
                check(abs(at[0]) < 0.0118 - 0.0073, f"{name} visible at the loop {label}: {at}")
            path = accessor(doc, binary, next(fire["samplers"][c["sampler"]]["output"] for c in fire["channels"]
                                              if c["target"].get("node") == node and c["target"]["path"] == "translation"))
            out = max(v[0] for v in path)
            print(f"{name.upper()} thrown out to x {out * 1000:.0f} mm")
            check(out > 0.06, f"{name} never leaves the gun (max x {out:.3f})")
            if name == "Case":
                # Last key outside the receiver (|x| > 11.8 mm): the case must be well away from the
                # port there, not vanish while still at it.
                times = channel(doc, binary, fire, node, "translation")[0]
                shown = [i for i, v in enumerate(path) if abs(v[0]) > 0.0118]
                ejection = node_world(doc, node_named(doc, "Ejection"))
                if shown:
                    i = shown[-1]
                    gap = math.dist(path[i], ejection)
                    first_clear = next((j for j in shown if path[j][0] - 0.0060 > 0.0220), None)
                    print(f"CASE out of the receiver keys {shown[0]}..{i}; clear of the port from key {first_clear}; "
                          f"last shown key {i} t={times[i]:.4f} s at godot {tuple(round(c, 4) for c in path[i])}, "
                          f"{gap * 1000:.0f} mm from Ejection {tuple(round(c, 4) for c in ejection)}; hidden at key {i + 1} t={times[min(i + 1, len(times) - 1)]:.4f} s")
                    check(gap >= 0.12, f"Case vanishes only {gap:.3f} m from the Ejection marker")
                    check(i == len(path) - 2, f"Case hidden before the cycle's last frame (key {i} of {len(path) - 1})")
                else:
                    check(False, "Case never leaves the receiver")
    b = first_last(doc, binary, fire, node_named(doc, "Bolt"), "translation")
    check(b is not None and close(b[1], b[2], 1e-5), "bolt does not return to its start")
    if b:
        values = accessor(doc, binary, next(fire["samplers"][c["sampler"]]["output"] for c in fire["channels"]
                                            if c["target"].get("node") == node_named(doc, "Bolt") and c["target"]["path"] == "translation"))
        travel = max(abs(v[2] - b[1][2]) for v in values)
        print(f"BOLT travel {travel * 1000:.1f} mm")
        check(travel > 0.03, "bolt barely moves")

    check(channel(doc, binary, fire, node_named(doc, "Charging_Handle"), "translation") is None,
          "fire_cycle moves the Charging_Handle (the M60's handle does not reciprocate)")

charge = animations.get("charge")
if charge:
    ch = channel(doc, binary, charge, node_named(doc, "Charging_Handle"), "translation")
    check(ch is not None, "charge does not move the Charging_Handle")
    if ch:
        times, values = ch
        duration = times[-1] - times[0]
        travel = max(math.dist(v, values[0]) for v in values)
        back = max(v[2] - values[0][2] for v in values)
        sideways = max(math.hypot(v[0] - values[0][0], v[1] - values[0][1]) for v in values)
        print(f"CHARGE duration {duration:.3f} s, Charging_Handle travel {travel * 1000:.1f} mm back (godot +Z {back * 1000:.1f} mm), "
              f"off-axis {sideways * 1000:.2f} mm; rest {tuple(round(c, 4) for c in values[0])}")
        check(abs(duration - 0.6) < 0.02, f"charge lasts {duration:.3f} s, expected 0.6")
        check(travel >= 0.12 and back >= 0.12, f"charge moves the Charging_Handle only {travel:.3f} m")
        check(sideways < 1e-4, "charge moves the handle off the slot's axis")
        check(close(values[0], values[-1], 1e-5), "Charging_Handle does not return home at the end of charge")
        grab_rest = node_world(doc, node_named(doc, "ChargingGrab"))
        print(f"CHARGING_GRAB godot rest {tuple(round(c, 4) for c in grab_rest)} -> back {tuple(round(c, 4) for c in (grab_rest[0], grab_rest[1], grab_rest[2] + back))}")
    bolt_ch = channel(doc, binary, charge, node_named(doc, "Bolt"), "translation")
    check(bolt_ch is not None, "charge does not move the Bolt")
    if bolt_ch:
        values = bolt_ch[1]
        bolt_back = max(v[2] - values[0][2] for v in values)
        print(f"CHARGE Bolt pushed back {bolt_back * 1000:.1f} mm and released")
        check(bolt_back >= 0.02, "charge barely moves the Bolt")
        check(close(values[0], values[-1], 1e-5), "Bolt does not end charge back on the sear")

pull = animations.get("trigger_pull")
if pull:
    r = first_last(doc, binary, pull, trigger, "rotation")
    check(r is not None and not same_rotation(r[1], r[2], 1e-4), "trigger_pull does not turn the Trigger")
    if r:
        angle = 2 * math.degrees(math.acos(min(1.0, abs(sum(x * y for x, y in zip(r[1], r[2]))))))
        print(f"TRIGGER pull {angle:.1f} deg")

# Triangle budget (the user asked for a lighter mesh, 2026-12-14): unique mesh data in the glb and
# what is drawn (every node's mesh, so the 15 belt rounds and links count 15 times).
def mesh_tris(mesh):
    total = 0
    for prim in doc["meshes"][mesh]["primitives"]:
        acc = prim["indices"] if "indices" in prim else prim["attributes"]["POSITION"]
        total += doc["accessors"][acc]["count"] // 3
    return total


UNIQUE_MAX, DRAWN_MAX = 24000, 28000
unique = sum(mesh_tris(i) for i in range(len(doc["meshes"])))
drawn = sum(mesh_tris(n["mesh"]) for n in doc["nodes"] if "mesh" in n)
print(f"TRIANGLES glb {unique} (max {UNIQUE_MAX}), drawn {drawn} (max {DRAWN_MAX})")
check(unique <= UNIQUE_MAX, f"glb has {unique} triangles, budget {UNIQUE_MAX}")
check(drawn <= DRAWN_MAX, f"{drawn} triangles drawn, budget {DRAWN_MAX}")

print("M60_TEST", "PASS" if not failures else f"FAIL ({len(failures)})")
sys.stdout.flush()
if failures:
    sys.exit(1)
