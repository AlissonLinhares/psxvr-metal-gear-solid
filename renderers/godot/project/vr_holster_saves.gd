extends RefCounted
## Hip holsters (vr_inventory.gd) kept beside each memory-card save, so loading a save puts back
## what sat on the hips when it was written. The memory card itself is untouched: the slots go
## to a separate file, keyed by the save's own identity (disc, difficulty, play time and area,
## which the native save list decodes from the save's file name, save_state.gd).
##
## observe() follows the native Save/Load screen (save_state.gd's current view) every frame:
##  - saving: a file that appears in the list after it was first shown is the one just written
##    (an overwrite under the same name is caught when the result is shown);
##  - loading: the save under the cursor once the screen leaves browsing is the one read; the
##    holsters to restore are handed back once the screen has closed.

const BROWSE := 0
const CHECKING := 1
const BUSY := 3
const RESULT := 4
const SECTION := "holsters"
## Each gun's own state when it was put away (vr_inventory.gd gun_memory): magazine in or out,
## its rounds, the chambered round, the slide; so a gun loaded from a save comes as it was kept.
const GUNS_SECTION := "guns"
## Whether the player had the VR field manual (vr_manual.gd) when the save was written.
const MANUAL_SECTION := "manual"

var path := "user://vr_holsters.cfg"
## Names an object (side, id) for the logs; vr_inventory.gd gives the inventory names.
var name_of := func(side: int, id: int) -> String: return "%d:%d" % [side, id]

var _generation := 0
var _loading := false
var _listed := false
var _known := {}
var _stored := false
var _selected := ""
var _load_key := ""
var _load_ready := false
## The guns of the save a load just read ({} when it stored none), until the inventory takes it.
var restored_guns: Variant = null
## The field manual of the save a load just read: true / false, or null when the save stored
## nothing (written before the manual existed), until the inventory takes it.
var restored_manual: Variant = null
## The load just read had a record (restored_manual is meaningful) once restored_guns is set.

## The save's identity, "" when the list could not decode its name.
static func key(entry: Dictionary) -> String:
	if not int(entry.get("metadata_valid", 0)): return ""
	return "d%d_l%d_c%d_%02d%02d_a%d" % [int(entry.get("disc", 0)), int(entry.get("difficulty", 0)),
		int(entry.get("completion", 0)), int(entry.get("hours", 0)), int(entry.get("minutes", 0)), int(entry.get("area", 0))]

## Follows the Save/Load screen; `holster` is the inventory's two slots. Returns the slots to
## restore once a load has finished, null otherwise.
func observe(view: Dictionary, holster: Array, guns: Dictionary = {}, manual: bool = false) -> Variant:
	if view.is_empty() or not view.get("active", false):
		if _load_ready and not _load_key.is_empty():
			restored_guns = read_guns(_load_key)
			restored_manual = read_manual(_load_key)
			var restored: Variant = read(_load_key)
			_load_ready = false
			_load_key = ""
			return restored
		return null
	var generation := int(view.get("generation", 0))
	if generation != _generation:
		_generation = generation
		_loading = bool(view.get("loading", false))
		_listed = false
		_known = {}
		_stored = false
		_selected = ""
		_load_key = ""
		_load_ready = false
	var state := int(view.get("state", CHECKING))
	var entries: Array = view.get("entries", [])
	# Files listed before the screen first browses were there already; later ones are new.
	var was_listed := _listed
	if state == BROWSE: _listed = true
	var fresh: Array = []
	for entry in entries:
		if not _known.has(int(entry.id)):
			_known[int(entry.id)] = true
			if was_listed: fresh.append(entry)
	var selected := ""
	for entry in entries:
		if int(entry.id) == int(view.get("selected_id", 0)): selected = key(entry)
	if not _listed: return null
	if _loading:
		if state == BROWSE:
			_selected = selected
			return null
		if _load_key.is_empty() and not _selected.is_empty():
			_load_key = _selected
			_load_ready = true
		return null
	# Saving: the new file just written, else (same name overwritten) the chosen one.
	if state == BROWSE: _selected = selected
	for entry in fresh:
		if write(key(entry), holster, guns, manual): _stored = true
	if state == RESULT and not _stored and write(_selected, holster, guns, manual): _stored = true
	return null

## Stores the two slots under a save; false when the save has no identity.
func write(save: String, holster: Array, guns: Dictionary = {}, manual: bool = false) -> bool:
	if save.is_empty(): return false
	var config := ConfigFile.new()
	config.load(path)
	var slots: Array = []
	for slot in holster:
		var entry: Dictionary = slot
		slots.append([] if entry.is_empty() else [int(entry.side), int(entry.id)])
	config.set_value(SECTION, save, slots)
	var kept := {}
	for id in guns: kept[int(id)] = (guns[id] as Dictionary).duplicate()
	config.set_value(GUNS_SECTION, save, kept)
	config.set_value(MANUAL_SECTION, save, manual)
	var error := config.save(path)
	print("MGS_VR holsters saved for %s: %s%s" % [save, describe_slots(holster), "" if error == OK else " (write failed: %d)" % error])
	return error == OK

## The guns stored under a save ({} when there are none: they come as the game loads them).
func read_guns(save: String) -> Dictionary:
	var config := ConfigFile.new()
	if save.is_empty() or config.load(path) != OK or not config.has_section_key(GUNS_SECTION, save): return {}
	var stored: Variant = config.get_value(GUNS_SECTION, save)
	if typeof(stored) != TYPE_DICTIONARY: return {}
	var guns := {}
	for id in stored:
		var state: Variant = stored[id]
		if typeof(state) == TYPE_DICTIONARY and int((state as Dictionary).get("weapon", -1)) == int(id): guns[int(id)] = state
	print("MGS_VR guns loaded for %s: %s" % [save, guns])
	return guns

## Whether the player had the field manual in a save; null when the save stored nothing.
func read_manual(save: String) -> Variant:
	var config := ConfigFile.new()
	if save.is_empty() or config.load(path) != OK or not config.has_section_key(MANUAL_SECTION, save): return null
	return bool(config.get_value(MANUAL_SECTION, save))

## The slots stored under a save, null when there are none.
func read(save: String) -> Variant:
	var config := ConfigFile.new()
	if save.is_empty() or config.load(path) != OK or not config.has_section_key(SECTION, save):
		print("MGS_VR holsters: nothing stored for %s" % save)
		return null
	var stored: Variant = config.get_value(SECTION, save)
	if typeof(stored) != TYPE_ARRAY or (stored as Array).size() != 2: return null
	var holster: Array = []
	for slot in stored:
		if typeof(slot) == TYPE_ARRAY and (slot as Array).size() == 2:
			holster.append({"side": int(slot[0]), "id": int(slot[1])})
		else:
			holster.append({})
	print("MGS_VR holsters loaded for %s: %s" % [save, describe_slots(holster)])
	return holster

## "left=MEDICINE right=SOCOM" for the logs.
func describe_slots(holster: Array) -> String:
	var names: Array = []
	for index in holster.size():
		var slot: Dictionary = holster[index]
		var label := "-" if slot.is_empty() else String(name_of.call(int(slot.side), int(slot.id)))
		names.append("%s=%s" % ["left" if index == 0 else "right", label])
	return " ".join(names)
