extends SceneTree
## Hip holsters kept with the saves (vr_holster_saves.gd, vr_inventory.gd observe_saves): saving
## stores both slots beside the save just written (new file or same name overwritten), a later
## run that loads that save gets them back once its gameplay lists the inventory, and a cancelled
## load, an unknown save or a save without identity changes nothing.

const Cleanup = preload("res://tests/vr_cleanup.gd")
const VrHolsterSaves = preload("res://vr_holster_saves.gd")
const PATH := "user://vr_holsters_test.cfg"
const ITEM := 0
const WEAPON := 1
const MEDICINE := 14
const SOCOM := 0
const RATION := 13

var failures := 0

func check(condition: bool, message: String) -> void:
	if condition: return
	push_error(message)
	failures += 1

func _initialize() -> void:
	call_deferred("run")

## A save list row as save_state.gd decodes it.
func entry(id: int, minutes: int, area: int, valid: int = 1) -> Dictionary:
	return {"id": id, "hours": 4, "minutes": minutes, "disc": 2, "difficulty": 2, "completion": 0,
		"area": area, "metadata_valid": valid, "location": "Area %d" % area}

func view(generation: int, loading: bool, state: int, entries: Array, selected: int = 0) -> Dictionary:
	return {"active": true, "generation": generation, "loading": loading, "state": state,
		"entries": entries, "selected_id": selected}

## Shows the frames to the tracker; returns what the last one handed back.
func play(saves: RefCounted, frames: Array, holster: Array) -> Variant:
	var result: Variant = null
	for frame in frames:
		var back: Variant = saves.observe(frame, holster)
		if back != null: result = back
	return result

func fresh(path: String = PATH) -> RefCounted:
	var saves := VrHolsterSaves.new()
	saves.path = path
	return saves

## The inventory snapshot the native game would present (inventory_actions.gd get_snapshot).
class Snapshot extends Node:
	var current: Dictionary = {}
	func get_snapshot() -> Dictionary:
		return current.duplicate(true)

func run() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))
	var old := entry(1, 10, 20)
	var written := entry(2, 45, 21)
	var held := [{"side": ITEM, "id": MEDICINE}, {"side": WEAPON, "id": SOCOM}]
	var BROWSE: int = VrHolsterSaves.BROWSE
	var CHECKING: int = VrHolsterSaves.CHECKING
	var BUSY: int = VrHolsterSaves.BUSY
	var RESULT: int = VrHolsterSaves.RESULT

	# New Save: the list is read (CHECKING), browsed, then the new file shows up after the write.
	var saves := fresh()
	play(saves, [view(1, false, CHECKING, []), view(1, false, CHECKING, [old]), view(1, false, BROWSE, [old], 0),
		view(1, false, BUSY, [old]), view(1, false, RESULT, [old, written]), {}], held)
	check(saves.read(VrHolsterSaves.key(written)) == held, "New save did not keep the holsters")
	check(saves.read(VrHolsterSaves.key(old)) == null, "The save already on the card got holsters too")

	# A later run (new tracker, same file) loads that save: the slots come back once the screen closes.
	saves = fresh()
	var empty := [{}, {}]
	var loading := [view(1, true, CHECKING, [old, written]), view(1, true, BROWSE, [old, written], 1),
		view(1, true, BROWSE, [old, written], 2), view(1, true, BUSY, [old, written], 2)]
	check(play(saves, loading, empty) == null, "Holsters came back before the load finished")
	check(play(saves, [{}], empty) == held, "Loading the save did not give back its holsters")
	check(play(saves, [{}, {}], empty) == null, "The same load gave its holsters back twice")

	# Cancelling the load screen restores nothing.
	saves = fresh()
	check(play(saves, [view(2, true, CHECKING, [old, written]), view(2, true, BROWSE, [old, written], 2), {}], empty) == null,
		"A cancelled load restored holsters")

	# Loading a save that has no stored slots (made before this feature) changes nothing.
	saves = fresh()
	check(play(saves, [view(3, true, CHECKING, [old, written]), view(3, true, BROWSE, [old, written], 1),
		view(3, true, BUSY, [old, written], 1), {}], empty) == null, "A save without holsters restored some")

	# Saving over a file with the same name (no new file in the list): the chosen save is updated.
	saves = fresh()
	var other := [{"side": ITEM, "id": RATION}, {}]
	play(saves, [view(4, false, CHECKING, [old, written]), view(4, false, BROWSE, [old, written], 2),
		view(4, false, BUSY, [old, written], 2), view(4, false, RESULT, [old, written], 2), {}], other)
	check(saves.read(VrHolsterSaves.key(written)) == other, "Overwriting a save did not update its holsters")

	# A save whose name the list could not decode has no identity: nothing is written.
	saves = fresh()
	var odd := entry(9, 0, 0, 0)
	play(saves, [view(5, false, CHECKING, [old]), view(5, false, BROWSE, [old]), view(5, false, RESULT, [old, odd]), {}], held)
	check(VrHolsterSaves.key(odd) == "" and not saves.write(VrHolsterSaves.key(odd), held), "A save without identity was stored")

	# Distinct saves (play time, area, disc) have distinct keys.
	check(VrHolsterSaves.key(old) != VrHolsterSaves.key(written), "Two saves share a key")
	var disc1 := entry(2, 45, 21)
	disc1.disc = 1
	check(VrHolsterSaves.key(disc1) != VrHolsterSaves.key(written), "Discs share a key")

	# The inventory: the load's slots wait for the loaded game's inventory (a later epoch), then
	# go on the hips; what the save no longer owns leaves its slot.
	fresh().write(VrHolsterSaves.key(written), held)
	var inventory = load("res://vr_inventory.gd").new()
	inventory.holster_saves.path = PATH
	var snapshot := Snapshot.new()
	inventory.actions = snapshot
	snapshot.current = {"epoch": 3, "entries": [{"side": ITEM, "id": RATION, "quantity": 1}]}
	inventory.observe_saves(view(7, true, CHECKING, [old, written]))
	inventory.observe_saves(view(7, true, BROWSE, [old, written], 2))
	inventory.observe_saves(view(7, true, BUSY, [old, written], 2))
	inventory.observe_saves({})
	check(inventory.restored_holster != null, "The inventory did not take the loaded holsters")
	inventory._apply_restored_holster()
	check(inventory.holster == [{}, {}], "Holsters restored against the old game's inventory")
	snapshot.current = {"epoch": 4, "entries": [{"side": ITEM, "id": MEDICINE, "quantity": 1}, {"side": WEAPON, "id": SOCOM, "quantity": 12}]}
	inventory._apply_restored_holster()
	check(inventory.holster == held, "Loaded holsters not on the hips: %s" % [inventory.holster])
	check(inventory.restored_holster == null, "Loaded holsters applied but still pending")
	# The same load in a game that no longer has the SOCOM: its slot empties, the medicine stays.
	inventory.holster = [{}, {}]
	inventory.observe_saves(view(9, true, CHECKING, [old, written]))
	inventory.observe_saves(view(9, true, BROWSE, [old, written], 2))
	inventory.observe_saves(view(9, true, BUSY, [old, written], 2))
	inventory.observe_saves({})
	snapshot.current = {"epoch": 5, "entries": [{"side": ITEM, "id": MEDICINE, "quantity": 1}]}
	inventory._apply_restored_holster()
	inventory._drop_used_up()
	check(inventory.holster == [{"side": ITEM, "id": MEDICINE}, {}], "Unowned weapon kept its slot: %s" % [inventory.holster])
	Cleanup.free_unready(inventory) # and the snapshot it reads

	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))
	print("PASS: vr_holster_saves_test" if failures == 0 else "TEST failures=%d" % failures)
	Cleanup.release(self)
	quit(1 if failures > 0 else 0)
