extends RefCounted
## What a VR test releases before it quits, so that Godot reports only real leaks at exit:
## the nodes it left in the tree and the parsed gun models, which the game keeps until it closes.

const VrGuns = preload("res://vr_guns.gd")

static func release(tree: SceneTree) -> void:
	for node in tree.root.get_children(): node.free()
	for model in VrGuns._parsed_files.values(): model.free()
	VrGuns._parsed_files.clear()

## Frees `node` and the parts it made but never put in the tree: a test that skips setup() or
## _ready() leaves them outside, where freeing the node alone does not reach them.
static func free_unready(node: Node) -> void:
	var loose: Array[Node] = [node]
	for owner in loose:
		for part in [owner] + owner.find_children("*", "", true, false):
			for property in part.get_property_list():
				if not property.usage & PROPERTY_USAGE_SCRIPT_VARIABLE: continue
				var value = part.get(property.name)
				if not is_instance_valid(value) or not value is Node: continue
				if value.get_parent() == null and not value.is_inside_tree() and value not in loose: loose.append(value)
	for part in loose:
		if is_instance_valid(part): part.free()

## Puts the test's own node in the place of the one `node` made for itself, freeing that one.
static func put(node: Node, member: String, value: Node) -> void:
	var made = node.get(member)
	if is_instance_valid(made) and made != value and made.get_parent() == null: free_unready(made)
	node.set(member, value)
