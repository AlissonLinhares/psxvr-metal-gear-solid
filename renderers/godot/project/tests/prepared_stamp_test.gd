extends SceneTree
## Prepared content is hashed once; later starts trust prepared_stamp.gd until something is wrong.

const Content = preload("res://content_catalog.gd")
const Stamp = preload("res://prepared_stamp.gd")
const Registry = preload("res://mod_registry.gd")
const Materials = preload("res://reference_materials.gd")
const Composition = preload("res://model_composition.gd")
const TEXTURE := "mgs/integral-j/disc1/stage/s00a/0007.p"
const MODEL := "mgs/integral-j/disc1/stage/s00a/0008.k"
var failures := 0
var work := ""
var first := ""

func check(value: bool, message: String) -> void:
	if not value:
		failures += 1
		push_error(message)

func store(path: String, text: String) -> void:
	FileAccess.open(path, FileAccess.WRITE).store_string(text)

func entry(identity: String, kind: String, path: String, names: Array) -> Dictionary:
	var files := {}
	for file in names: files[file] = FileAccess.get_sha256(first.path_join(file))
	var source := "ab".repeat(32)
	return {"kind": kind, "path": path, "sha256": source, "contentId": "sha256:" + (identity + "\n" + source).sha256_text(),
		"preparedFiles": files, "preparedRevision": JSON.stringify(files, "", true).sha256_text()}

func fixture(name: String) -> void:
	first = work.path_join(name).path_join("godot-content")
	DirAccess.make_dir_recursive_absolute(first)
	var image := Image.create(1, 1, false, Image.FORMAT_RGBA8)
	for file in ["0007.png", "0007.stp.png"]: image.save_png(first.path_join(file))
	store(first.path_join("0008.gltf"), '{"asset":{"version":"2.0"}}')
	var assets := {TEXTURE: entry(TEXTURE, "texture", "0007.png", ["0007.png", "0007.stp.png"]),
		MODEL: entry(MODEL, "model", "0008.gltf", ["0008.gltf"])}
	store(first.path_join("catalog.json"), JSON.stringify({"schema": 1, "edition": "integral-j", "disc": 1, "assets": assets, "maps": {}}))

func start() -> String:
	return Content.new().load_root(first, false, true)

func stamped() -> bool:
	return FileAccess.file_exists(Stamp.path_for(first))

func _initialize() -> void:
	work = ProjectSettings.globalize_path("user://prepared-stamp-%d" % Time.get_ticks_usec())
	fixture("valid")
	check(start().is_empty() and stamped(), "A full check that passed left no note")
	check(Stamp.matches(first, FileAccess.get_sha256(first.path_join("catalog.json"))), "The note is not about this catalog")
	# A changed file goes unnoticed only if nothing is hashed.
	store(first.path_join("0007.stp.png"), "changed")
	var content := Content.new()
	check(content.load_root(first, false, true).is_empty(), "Content that already passed was hashed again")
	check(content.verified_assets == 2 and content.assets[TEXTURE].preparedRevision.length() == 64, "Counts or revisions depend on the note")
	check("missing or changed" in Content.new().load_root(first), "The editor and tools stopped checking files")
	var catalog := FileAccess.get_file_as_string(first.path_join("catalog.json"))
	store(first.path_join("catalog.json"), catalog + "\n")
	check("missing or changed" in start(), "A changed catalog was not checked")
	store(first.path_join("catalog.json"), catalog.replace("s00a/0007.p\":{", "s00a/0009.p\":{"))
	Stamp.write(first, FileAccess.get_sha256(first.path_join("catalog.json")))
	check("identity mismatch" in start(), "The catalog itself is no longer checked")
	store(Stamp.path_for(first), "not json")
	check(not Stamp.matches(first, ""), "A damaged note was accepted")
	# What tools/prepare_player_content.py writes.
	store(Stamp.path_for(first), '{"catalog": "%s", "check": 1}' % "ab".repeat(32))
	check(Stamp.matches(first, "ab".repeat(32)) and not Stamp.matches(first, "cd".repeat(32)), "The converter's note is not understood")
	store(Stamp.path_for(first), '{"catalog": "%s", "check": 0}' % "ab".repeat(32))
	check(not Stamp.matches(first, "ab".repeat(32)), "An older check was trusted")

	fixture("damaged")
	store(first.path_join("0007.png"), "changed")
	check("missing or changed: 0007.png" in start() and not stamped(), "Damaged content passed its first check")

	for missing in ["0007.png", "0008.gltf"]:
		fixture("missing-" + missing)
		start()
		DirAccess.remove_absolute(first.path_join(missing))
		content = Content.new()
		check(content.load_root(first, false, true).is_empty() and stamped(), "Cannot prepare the missing file check")
		var loaded: Object = null
		Engine.print_error_messages = false # Godot reports the missing file too.
		if missing == "0007.png":
			var materials := Materials.new()
			materials.initialize(content.assets, Registry.new(), content.root)
			loaded = materials.texture_for(TEXTURE, false)
		else: loaded = Composition.new().load_model(content.root, content.assets, MODEL, Registry.new())
		Engine.print_error_messages = true
		check(loaded == null, "A missing file was loaded: " + missing)
		check(not stamped(), "The note outlived a missing file: " + missing)
		check(("missing or changed: " + missing) in start(), "The next start did not name the missing file")

	fixture("read-only")
	DirAccess.make_dir_recursive_absolute(Stamp.path_for(first).path_join("in the way"))
	check(start().is_empty() and start().is_empty(), "A note that cannot be written stopped the game")
	check(DirAccess.get_files_at(first.get_base_dir()).is_empty(), "An unfinished note was left behind")
	Stamp.reject(work.path_join("elsewhere/mod.png"))
	remove(work)
	print("MGS_PREPARED_STAMP_TEST failures=%d" % failures)
	quit(1 if failures else 0)

func remove(folder: String) -> void:
	for file in DirAccess.get_files_at(folder): DirAccess.remove_absolute(folder.path_join(file))
	for child in DirAccess.get_directories_at(folder): remove(folder.path_join(child))
	DirAccess.remove_absolute(folder)
