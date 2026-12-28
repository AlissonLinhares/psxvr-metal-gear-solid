@tool
extends RefCounted
## The note that prepared content passed the full check, so that later starts do not hash its
## tens of thousands of files again. "godot-content.verified.json" is written beside the folder
## "godot-content" and names the exact catalog.json it is about: a new conversion or a changed
## catalog is checked again. tools/prepare_player_content.py writes the same note, because the
## catalog it makes holds the hashes of the files it has just read back.

## Raise this when the full check looks at more than before.
const CHECK := 1

static func path_for(directory: String) -> String:
	return directory.trim_suffix("/") + ".verified.json"

static func matches(directory: String, catalog_hash: String) -> bool:
	if not FileAccess.file_exists(path_for(directory)): return false
	var parser := JSON.new()
	if parser.parse(FileAccess.get_file_as_string(path_for(directory))) != OK: return false
	var note = parser.data
	return note is Dictionary and note.get("check") == CHECK and note.get("catalog") == catalog_hash

## False if it cannot be written: the content is then simply checked again next time.
static func write(directory: String, catalog_hash: String) -> bool:
	var path := path_for(directory)
	var pending := "%s.%d.pending" % [path, OS.get_process_id()]
	var file := FileAccess.open(pending, FileAccess.WRITE)
	if file == null: return false
	var stored := file.store_string(JSON.stringify({"catalog": catalog_hash, "check": CHECK}))
	file.close()
	if stored and DirAccess.rename_absolute(pending, path) == OK: return true
	DirAccess.remove_absolute(pending)
	return false

## A prepared file turned out missing or unreadable: the next start checks everything again and
## says what is wrong. Files outside prepared content, such as those of mods, change nothing.
static func reject(file: String) -> void:
	var directory := file.get_base_dir()
	while not directory.is_empty() and directory != directory.get_base_dir():
		if FileAccess.file_exists(directory.path_join("catalog.json")):
			if FileAccess.file_exists(path_for(directory)): DirAccess.remove_absolute(path_for(directory))
			return
		directory = directory.get_base_dir()
