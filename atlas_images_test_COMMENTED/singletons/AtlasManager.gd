## Place this file at: res://singletons/AtlasManager.gd
## Add to AutoLoad as "AtlasManager".
## Godot 4.4 — Robust multi-category atlas loader with JSON rect parsing.

extends Node # Inherit from Node so this can be used as a singleton

# Signals for notifying when atlases and sprites are loaded/registered
signal atlas_loaded(category: String, atlas_name: String) # Emitted when an atlas is loaded
signal sprite_registered(category: String, atlas_name: String, sprite_name: String) # Emitted when a sprite is registered

# Root directory for atlas images (can be overridden by project setting)
var root_dir: String = "res://atlas_images" # Default root directory for atlases

# Supported image file extensions for atlases
const SUPPORTED_IMAGE_EXTS := [".png", ".webp", ".svg", ".jpg", ".jpeg"] # List of supported image extensions
const JSON_EXT := ".json" # Extension for JSON files containing sprite rects

# Atlas class to store atlas data
class Atlas:
	var name: String # Name of the atlas
	var image_path: String # Path to the atlas image file
	var texture: Texture2D # Loaded texture for the atlas
	var sprites: Dictionary = {} # Dictionary mapping sprite names to Rect2i regions
	var meta: Dictionary = {} # Optional metadata from JSON
	var mtime: int = 0 # Last modified time of the image file
	func _init(_name: String, _path: String, _tex: Texture2D, _mtime: int) -> void:
		name = _name
		image_path = _path
		texture = _tex
		mtime = _mtime

# Internal database of loaded atlases
var _db: Dictionary = {}                    # category -> atlas_name -> Atlas
var _region_cache: Dictionary = {}          # "cat/atlas/name/" -> AtlasTexture (cache for region textures)
var _json_mtimes: Dictionary = {}           # image_path -> json mtime (cache for JSON file modification times)

# Called when the singleton is ready
func _ready() -> void:
	# Optionally override root_dir from project settings
	if ProjectSettings.has_setting("atlas/root_dir"):
		root_dir = str(ProjectSettings.get_setting("atlas/root_dir"))
	load_all() # Load all atlases

# Loads all atlases from root_dir, optionally incrementally
func load_all(load_incrementally: bool = false) -> void:
	"""
	Loads all atlases from root_dir.

	By default, this function will clear the internal atlas database and reload
	all atlases from scratch. If load_incrementally is true, this function will
	only update changed atlases (based on image modification times) and keep the
	already loaded atlases intact.

	load_incrementally is a boolean flag that determines whether to load
	atlases incrementally (i.e. only update changed atlases) or from scratch.
	"""
	var root_abs: String = ProjectSettings.globalize_path(root_dir) # Get absolute path
	if not DirAccess.dir_exists_absolute(root_abs): # Check if directory exists
		push_warning("AtlasManager: root_dir not found: %s" % root_dir)
		return
	if not incremental:
		_db.clear() # Clear atlas database
		_region_cache.clear() # Clear region cache
		_json_mtimes.clear() # Clear JSON mtime cache
	var dir: DirAccess = DirAccess.open(root_dir) # Open root directory
	if dir == null:
		push_warning("AtlasManager: cannot open %s" % root_dir)
		return
	dir.list_dir_begin() # Begin listing directory
	while true:
		var entry: String = dir.get_next() # Get next entry
		if entry == "":
			break
		if entry == "." or entry == "..":
			continue
		if dir.current_is_dir(): # If entry is a directory, treat as category
			var cat_path: String = root_dir + "/" + entry
			_scan_category(entry, cat_path, incremental) # Scan category directory
	dir.list_dir_end() # End directory listing

# Scans a category directory for atlas images and JSON files
func _scan_category(category: String, cat_path: String, incremental: bool) -> void:
	var cat_dir: DirAccess = DirAccess.open(cat_path) # Open category directory
	if cat_dir == null:
		return
	if not _db.has(category):
		_db[category] = {} # Create category entry in database
	cat_dir.list_dir_begin()
	while true:
		var file: String = cat_dir.get_next() # Get next file
		if file == "":
			break
		if file == "." or file == "..":
			continue
		if cat_dir.current_is_dir():
			continue # Only process files, not subdirectories
		var lower: String = file.to_lower() # Lowercase filename
		for ext in SUPPORTED_IMAGE_EXTS: # Check for supported image extensions
			if lower.ends_with(ext):
				var atlas_name: String = file.substr(0, file.length() - ext.length()) # Get atlas name
				var image_path: String = cat_path + "/" + file # Full image path
				var json_path: String = cat_path + "/" + atlas_name + JSON_EXT # Corresponding JSON path
				var image_mtime: int = FileAccess.get_modified_time(image_path) # Image file mtime
				var json_mtime: int = 0
				if FileAccess.file_exists(json_path):
					json_mtime = FileAccess.get_modified_time(json_path) # JSON file mtime
				# Incremental skip if unchanged
				# Incremental mode: check if atlas is already in database
				# with matching mtimes for both image and JSON files.
				# If so, skip loading and parsing the atlas.
				if incremental and _db[category].has(atlas_name):
					var prev: Atlas = _db[category][atlas_name] # Previous Atlas instance
					var prev_j: int = int(_json_mtimes.get(image_path, -1)) # Previous JSON file mtime
					# Check if image and JSON mtimes match previous values
					if prev != null and prev.mtime == image_mtime and prev_j == json_mtime:
						continue # Skip loading and parsing atlas if unchanged
				# Load texture
				var tex: Texture2D = load(image_path)
				if tex == null:
					push_warning("AtlasManager: failed to load texture: %s" % image_path)
					continue
				var atlas := Atlas.new(atlas_name, image_path, tex, image_mtime) # Create Atlas instance
				var parsed: Dictionary = _load_sprite_rects(json_path) # Parse JSON for sprite rects
				atlas.sprites = parsed["rects"] # Assign sprite rects
				atlas.meta = parsed["meta"] # Assign metadata
				_db[category][atlas_name] = atlas # Store atlas in database
				_json_mtimes[image_path] = json_mtime # Store JSON mtime
				# Invalidate region cache for this atlas
				# Iterate over all keys in the region cache
				# and remove any that match the current atlas
				# (based on category and atlas name).
				#
				# tag is a string that is used to match the
				# region cache keys with the current atlas.
				# It is constructed by concatenating the category
				# and atlas name with a slash.
				# e.g. "my_category/my_atlas/"
				#
				# The find() method is used to search the key
				# string for the tag. If the tag is found, the
				# key is removed from the cache.
				var tag: String = "/%s/%s/" % [category, atlas_name]
				for key in _region_cache.keys():
					if String(key).find(tag) != -1:
						_region_cache.erase(key)
				emit_signal("atlas_loaded", category, atlas_name) # Emit atlas loaded signal
				for sname in atlas.sprites.keys():
					emit_signal("sprite_registered", category, atlas_name, sname) # Emit sprite registered signal
				break # Stop checking other extensions for this filename
	cat_dir.list_dir_end()

# Loads sprite rects from a JSON file, supports multiple formats
func _load_sprite_rects(json_path: String) -> Dictionary:
	var out: Dictionary = {"rects": {}, "meta": {}} # Output dictionary
	if not FileAccess.file_exists(json_path):
		return out
	var txt: String = FileAccess.get_file_as_string(json_path) # Read JSON file
	if txt == "":
		return out

	var parsed: Variant = JSON.parse_string(txt) # Parse JSON
	if parsed == null:
		push_warning("AtlasManager: invalid JSON: %s" % json_path)
		return out

	# Case A: Array forms
	if parsed is Array:
		for item in parsed:
			# A1) Direct rect objects: {x,y,w,h,name?}
			# If the item is a dictionary and it has an "x" key, it's a direct rect object.
			# The _rect_from_any function is used to create a Rect2i from the dictionary.
			# The size property of the Rect2i is checked to make sure it's not empty.
			# If the size is not empty, the rect is added to the output dictionary's "rects"
			# key. The name of the rect is created by taking the value of the "name" key
			# from the dictionary, or if it doesn't exist, by concatenating "sprite_" with
			# the number of rects already in the output dictionary. This is done so that
			# each rect has a unique name.
			if item is Dictionary and (item as Dictionary).has("x"):
				var rec: Rect2i = _rect_from_any(item)
				if rec.size != Vector2i.ZERO:
					var nm: String = str(item.get("name", "sprite_%d" % (out["rects"] as Dictionary).size()))
					(out["rects"] as Dictionary)[nm] = rec
				continue
			# A2) Your format: { "name": {x,y,w,h} }
			# If the item is a dictionary with only one key-value pair,
			# and the value is also a dictionary with "x", "y", "w", and "h" keys,
			# then it's a valid entry in the "frames" object.
			# The _rect_from_any function is used to create a Rect2i from the inner dictionary.
			# The size property of the Rect2i is checked to make sure it's not empty.
			# If the size is not empty, the rect is added to the output dictionary's "rects"
			# key. The name of the rect is created by taking the key of the outer dictionary.
			# This is done so that each rect has a unique name.
			if item is Dictionary and (item as Dictionary).size() == 1:
				var k = (item as Dictionary).keys()[0]
				var inner = (item as Dictionary)[k]
				if inner is Dictionary and (inner as Dictionary).has("x"):
					var rec2: Rect2i = _rect_from_any(inner)
					if rec2.size != Vector2i.ZERO:
						(out["rects"] as Dictionary)[str(k)] = rec2
		return out

	# Case B: TexturePacker-ish {frames:{...}, meta:{...}}
	if parsed is Dictionary:
		if parsed.has("frames") and parsed["frames"] is Dictionary:
			for k in (parsed["frames"] as Dictionary).keys():
				var entry: Variant = (parsed["frames"] as Dictionary)[k]
				var rec_tp: Rect2i = Rect2i()
				if entry is Dictionary:
					if (entry as Dictionary).has("frame"):
						rec_tp = _rect_from_any((entry as Dictionary)["frame"])
					elif (entry as Dictionary).has("x"):
						rec_tp = _rect_from_any(entry)
				if rec_tp.size != Vector2i.ZERO:
					(out["rects"] as Dictionary)[str(k)] = rec_tp
			if parsed.has("meta"):
				out["meta"] = parsed["meta"]
			return out

		# Case C: {sprites:[ {x,y,w,h,name?}, ... ], meta?}
		if parsed.has("sprites") and parsed["sprites"] is Array:
			for item2 in parsed["sprites"]:
				var rec3: Rect2i = _rect_from_any(item2)
				if rec3.size != Vector2i.ZERO:
					var nm2: String = str(item2.get("name", "sprite_%d" % (out["rects"] as Dictionary).size()))
					(out["rects"] as Dictionary)[nm2] = rec3
			if parsed.has("meta"):
				out["meta"] = parsed["meta"]
			return out

	return out

# Converts a dictionary or variant to a Rect2i, supports multiple key names
func _rect_from_any(v: Variant) -> Rect2i:
	if v is Dictionary:
		var x: int = int((v as Dictionary).get("x", (v as Dictionary).get("left", -1))) # X position
		var y: int = int((v as Dictionary).get("y", (v as Dictionary).get("top", -1))) # Y position
		var w: int = int((v as Dictionary).get("w", (v as Dictionary).get("width", -1))) # Width
		var h: int = int((v as Dictionary).get("h", (v as Dictionary).get("height", -1))) # Height
		if x >= 0 and y >= 0 and w > 0 and h > 0:
			return Rect2i(x, y, w, h)
	return Rect2i()

# Returns all loaded categories
func get_categories() -> PackedStringArray:
	return PackedStringArray(_db.keys())

# Checks if a category exists
func has_category(category: String) -> bool:
	return _db.has(category)

# Returns all atlas names in a category
func get_atlases(category: String) -> PackedStringArray:
	if not _db.has(category):
		return PackedStringArray()
	return PackedStringArray(_db[category].keys())

# Checks if an atlas exists in a category
func has_atlas(category: String, atlas_name: String) -> bool:
	return _db.has(category) and _db[category].has(atlas_name)

# Returns all sprite names in an atlas
func get_sprite_names(category: String, atlas_name: String) -> PackedStringArray:
	var atlas := _get_atlas(category, atlas_name)
	if atlas == null:
		return PackedStringArray()
	return PackedStringArray(atlas.sprites.keys())

# Checks if a sprite exists in an atlas
func has_sprite(category: String, atlas_name: String, sprite_name: String) -> bool:
	var atlas := _get_atlas(category, atlas_name)
	if atlas == null:
		return false
	return atlas.sprites.has(sprite_name) or atlas.sprites.is_empty()

# Returns the region rect for a sprite in an atlas
func get_region_rect(category: String, atlas_name: String, sprite_name: String) -> Rect2i:
	var atlas := _get_atlas(category, atlas_name)
	if atlas == null:
		return Rect2i()
	if atlas.sprites.has(sprite_name):
		return atlas.sprites[sprite_name]
	if atlas.sprites.is_empty():
		return Rect2i(Vector2i.ZERO, Vector2i(atlas.texture.get_size()))
	return Rect2i()

# Returns the texture for an atlas
func get_texture(category: String, atlas_name: String) -> Texture2D:
	var atlas := _get_atlas(category, atlas_name)
	if atlas != null:
		return atlas.texture
	return null

# Returns an AtlasTexture for a sprite region, uses cache
func make_region_texture(category: String, atlas_name: String, sprite_name: String) -> Texture2D:
	var key: String = "%s/%s/%s/" % [category, atlas_name, sprite_name] # Cache key
	if _region_cache.has(key):
		return _region_cache[key]
	var atlas := _get_atlas(category, atlas_name)
	if atlas == null:
		push_warning("AtlasManager: atlas not found: %s/%s" % [category, atlas_name])
		return null
	var recti: Rect2i = get_region_rect(category, atlas_name, sprite_name)
	if recti.size == Vector2i.ZERO:
		push_warning("AtlasManager: sprite not found: %s/%s/%s" % [category, atlas_name, sprite_name])
		return null
	var at := AtlasTexture.new()
	at.atlas = atlas.texture
	at.region = Rect2(recti.position, recti.size)
	_region_cache[key] = at # Cache the region texture
	return at

# Creates a Sprite2D node for a sprite region
func make_sprite2d(category: String, atlas_name: String, sprite_name: String) -> Sprite2D:
	var tex := make_region_texture(category, atlas_name, sprite_name)
	if tex == null:
		return Sprite2D.new()
	var sp := Sprite2D.new()
	sp.texture = tex
	sp.centered = true
	return sp

# Creates a SpriteFrames resource for an animation from sprite regions
func make_spriteframes(category: String, atlas_name: String, sprite_names: PackedStringArray, fps: float = 12.0) -> SpriteFrames:
	var frames := SpriteFrames.new()
	frames.clear_all()
	frames.add_animation("default")
	frames.set_animation_speed("default", fps)
	for name in sprite_names:
		var t := make_region_texture(category, atlas_name, name)
		if t != null:
			frames.add_frame("default", t)
	return frames

# Finds sprites matching a regex pattern, optionally filtered by category/atlas
func find_sprites(pattern: String, category: String = "", atlas_name: String = "") -> Array:
	var rx := RegEx.new()
	var err := rx.compile(pattern)
	if err != OK:
		return []
	var results: Array = []
	for cat in _db.keys():
		if category != "" and cat != category:
			continue
		for atl in _db[cat].keys():
			if atlas_name != "" and atl != atlas_name:
				continue
			var atlas: Atlas = _db[cat][atl]
			if atlas.sprites.is_empty():
				if rx.search("_full") != null:
					results.append({"category":cat, "atlas":atl, "name":"_full"})
				continue
			for sname in atlas.sprites.keys():
				if rx.search(sname) != null:
					results.append({"category":cat, "atlas":atl, "name":sname})
	return results

# Prints the atlas tree for debugging
func debug_print_tree() -> void:
	print("\n[AtlasManager] Tree for ", root_dir)
	
	for cat in _db.keys():
		print("  • ", cat)
		for atl in _db[cat].keys():
			var a: Atlas = _db[cat][atl]
			print("    - ", atl, " (sprites:", a.sprites.size(), ")  ", a.image_path)
			if a.sprites.is_empty():
				print("      (no JSON; exposes a single '_full' region)")

# Internal helper to get an Atlas instance, with warnings
func _get_atlas(category: String, atlas_name: String) -> Atlas:
	if not _db.has(category):
		push_warning("AtlasManager: category not found: %s" % category)
		return null
	if not _db[category].has(atlas_name):
		push_warning("AtlasManager: atlas not found: %s/%s" % [category, atlas_name])
		return null
	return _db[category][atlas_name]
