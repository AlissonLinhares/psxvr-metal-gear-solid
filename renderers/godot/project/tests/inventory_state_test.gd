extends SceneTree
## Inventory state (inventory_state.gd): the native inventory packet is validated without ending
## the game over a magazine count the bandana pushed past the gun's size (bandana + FA-MAS crash,
## 2026-12-05: "Invalid inventory panel" closed the renderer). Real corruption is still refused,
## and the error names the refused panel.

const InventoryState = preload("res://inventory_state.gd")
const SESSION := [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16]
const EPOCH := 7

var failures := 0

func check(condition: bool, message: String) -> void:
	if condition: return
	push_error(message)
	failures += 1

func _initialize() -> void:
	call_deferred("run")

## One weapon panel (side 1) with the magazine flag; the description block is empty.
func packet(magazine: int, magazine_max: int, burst: int = 3) -> PackedByteArray:
	var data := PackedByteArray()
	data.resize(176 + 80)
	data.encode_u32(0, 1)              # schema
	data.encode_u32(4, EPOCH)
	data.encode_u32(8, 1)              # panels
	data.encode_u32(12, 80)            # stride
	data.encode_u32(16, 0xffffffff)    # no PAL key
	for i in 16: data[32 + i] = SESSION[i]
	# Description (subtitles layout from offset 48): schema, epoch, session, glyph stride.
	data.encode_u32(48, 1)
	data.encode_u32(52, EPOCH)
	for i in 16: data[64 + i] = SESSION[i]
	data.encode_u32(136, 80)
	var o := 176
	data.encode_u32(o, 1)              # weapon side
	data.encode_s32(o + 4, 2)          # FA-MAS
	data.encode_u32(o + 16, 5)         # icon
	data.encode_u32(o + 20, 128 | 4)   # magazine + count
	data.encode_s32(o + 24, 120)
	data.encode_s32(o + 28, 150)
	data.encode_s32(o + 36, magazine)
	data.encode_s32(o + 40, magazine_max)
	data.encode_s32(o + 44, burst)
	var name := "FA-MAS".to_ascii_buffer()
	for i in name.size(): data[o + 48 + i] = name[i]
	return data

func run() -> void:
	var state := InventoryState.new()
	state.session_id = PackedByteArray(SESSION)
	var context := {"epoch": EPOCH}
	# A normal magazine passes as it is.
	check(state.apply(packet(20, 25), context) == "", "A valid inventory packet was refused")
	check(state.pending.panels.size() == 1 and state.pending.panels[0].magazine == 20, "The magazine count changed")
	# Bandana: the refill came from a bigger magazine. The game goes on, the gun shows full.
	var error: String = state.apply(packet(25, 12), context)
	check(error == "", "A bandana-filled magazine ended the game: " + error)
	check(state.pending.panels[0].magazine == 12, "An overfull magazine is not shown full")
	# A negative count shows empty.
	check(state.apply(packet(-1, 12), context) == "" and state.pending.panels[0].magazine == 0, "A negative magazine is not shown empty")
	# Real corruption is still refused, and the error names the panel.
	error = state.apply(packet(10, 25, 7), context)
	check(error.begins_with("Invalid inventory panel") and "FA-MAS" in error and "\"burst\": 7" in error, "A corrupt panel was accepted or not named: " + error)
	check(state.apply(packet(10, 101), context).begins_with("Invalid inventory panel"), "A magazine size past 100 was accepted")
	if failures == 0: print("PASS: inventory_state_test")
	quit(1 if failures > 0 else 0)
