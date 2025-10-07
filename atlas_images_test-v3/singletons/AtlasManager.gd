## Place this file at: res://singletons/AtlasManager.gd
## Add to AutoLoad as **AtlasManager** (Project Settings → AutoLoad).
## Godot 4.4 — Robust multi-category atlas loader with JSON rect parsing + LAZY LOADING + MANIFEST PRELOAD + MEMORY REPORT.

extends Node
class_name AtlasManagerClass  # avoid name clash with the autoload node name "AtlasManager"

signal atlas_loaded(category: String, atlas_name: String)
signal sprite_registered(category: String, atlas_name: String, sprite_name: String)

# Root folder (override via Project Settings → "atlas/root_dir")
var root_dir: String = "res://atlas_images"

# Lazy loading toggle:
#  - true  => load all atlas textures during scan (eager)
#  - false => only parse JSON during scan; load textures on first use
var eager_load_textures: bool = false

const SUPPORTED_IMAGE_EXTS := [".png", ".webp", ".svg", ".jpg", ".jpeg"]
const JSON_EXT := ".json"

class Atlas:
	var name: String
	var image_path: String
	var texture: Texture2D                 # can be null until loaded
	var sprites: Dictionary = {}           # name -> Rect2i
	var meta: Dictionary = {}
	var mtime: int = 0                     # image file modified time
	func _init(_name: String, _path: String, _tex: Texture2D, _mtime: int) -> void:
		name = _name
		image_path = _path
		texture = _tex
		mtime = _mtime

# Store: category -> atlas_name -> Atlas
var _db: Dictionary = {}
# Cache for region textures: key = "cat/atlas/sprite/" -> AtlasTexture
var _region_cache: Dictionary = {}
# Track JSON mtime: key = image_path -> json_mtime (for incremental reload)
var _json_mtimes: Dictionary = {}
# Track manifest-preloaded regions: level_name -> Array[String keys]
var _manifest_tags: Dictionary = {}

func _ready() -> void:
	if ProjectSettings.has_setting("atlas/root_dir"):
		root_dir = String(ProjectSettings.get_setting("atlas/root_dir"))
	load_all()

# ─────────────────────────────────────────────────────────────────────────────
# (Re)scan the atlas folder tree
func load_all(incremental: bool = false) -> void:
	var root_abs: String = ProjectSettings.globalize_path(root_dir)
	if not DirAccess.dir_exists_absolute(root_abs):
		push_warning("AtlasManager: root_dir not found: %s" % root_dir)
		return
	if not incremental:
		_db.clear()
		_region_cache.clear()
		_json_mtimes.clear()
		_manifest_tags.clear()
	var dir: DirAccess = DirAccess.open(root_dir)
	if dir == null:
		push_warning("AtlasManager: cannot open %s" % root_dir)
		return
	dir.list_dir_begin()
	while true:
		var entry: String = dir.get_next()
		if entry == "": break
		if entry == "." or entry == "..": continue
		if dir.current_is_dir():
			var cat_path: String = root_dir.trim_suffix("/") + "/" + entry
			_scan_category(entry, cat_path, incremental)
	dir.list_dir_end()

func _scan_category(category: String, cat_path: String, incremental: bool) -> void:
	var cat_dir: DirAccess = DirAccess.open(cat_path)
	if cat_dir == null: return
	if not _db.has(category): _db[category] = {}
	cat_dir.list_dir_begin()
	while true:
		var file: String = cat_dir.get_next()
		if file == "": break
		if file == "." or file == "..": continue
		if cat_dir.current_is_dir(): continue
		var lower: String = file.to_lower()
		for ext in SUPPORTED_IMAGE_EXTS:
			if lower.ends_with(ext):
				var atlas_name: String = file.substr(0, file.length() - ext.length())
				var image_path: String = cat_path + "/" + file
				var json_path: String = cat_path + "/" + atlas_name + JSON_EXT
				var image_mtime: int = FileAccess.get_modified_time(image_path)
				var json_mtime: int = 0
				if FileAccess.file_exists(json_path):
					json_mtime = FileAccess.get_modified_time(json_path)
				# Incremental skip if unchanged
				if incremental and _db[category].has(atlas_name):
					var prev: Atlas = _db[category][atlas_name]
					var prev_j: int = int(_json_mtimes.get(image_path, -1))
					if prev != null and prev.mtime == image_mtime and prev_j == json_mtime:
						continue
				# Load (or defer) texture
				var tex: Texture2D = null
				if eager_load_textures:
					tex = load(image_path)
					if tex == null:
						push_warning("AtlasManager: failed to load texture: %s" % image_path)
						continue
				# Parse JSON rects
				var parsed: Dictionary = _load_sprite_rects(json_path)
				var atlas := Atlas.new(atlas_name, image_path, tex, image_mtime)
				atlas.sprites = parsed.get("rects", {})
				atlas.meta = parsed.get("meta", {})
				_db[category][atlas_name] = atlas
				_json_mtimes[image_path] = json_mtime
				# Invalidate region cache for this atlas
				var tag: String = "/%s/%s/" % [category, atlas_name]
				for key in _region_cache.keys():
					if String(key).find(tag) != -1:
						_region_cache.erase(key)
				emit_signal("atlas_loaded", category, atlas_name)
				for sname in atlas.sprites.keys():
					emit_signal("sprite_registered", category, atlas_name, sname)
				break # stop checking other extensions for this filename
	cat_dir.list_dir_end()

# ─────────────────────────────────────────────────────────────────────────────
# JSON parsing (supports multiple shapes, including array of {name:{x,y,w,h}})
func _load_sprite_rects(json_path: String) -> Dictionary:
	var out: Dictionary = {"rects": {}, "meta": {}}
	if not FileAccess.file_exists(json_path):
		return out
	var txt: String = FileAccess.get_file_as_string(json_path)
	if txt == "": return out
	var parsed: Variant = JSON.parse_string(txt)
	if parsed == null:
		push_warning("AtlasManager: invalid JSON: %s" % json_path)
		return out
	# A) Array forms
	if parsed is Array:
		for item in parsed:
			# A1) Direct rect objects: {x,y,w,h,name?}
			if item is Dictionary and (item as Dictionary).has("x"):
				var rec: Rect2i = _rect_from_any(item)
				if rec.size != Vector2i.ZERO:
					var nm: String = String(item.get("name", "sprite_%d" % (out["rects"] as Dictionary).size()))
					(out["rects"] as Dictionary)[nm] = rec
				continue
			# A2) Single-key object: {"Name": {x,y,w,h}}
			if item is Dictionary and (item as Dictionary).size() == 1:
				var k = (item as Dictionary).keys()[0]
				var inner = (item as Dictionary)[k]
				if inner is Dictionary:
					var rec2: Rect2i = _rect_from_any(inner)
					if rec2.size != Vector2i.ZERO:
						(out["rects"] as Dictionary)[String(k)] = rec2
		return out
	# B) TexturePacker-like: {frames:{...}, meta?}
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
					(out["rects"] as Dictionary)[String(k)] = rec_tp
			if parsed.has("meta"):
				out["meta"] = parsed["meta"]
			return out
		# C) Wrapper: {sprites:[...], meta?}
		if parsed.has("sprites") and parsed["sprites"] is Array:
			for item2 in parsed["sprites"]:
				var rec3: Rect2i = _rect_from_any(item2)
				if rec3.size != Vector2i.ZERO:
					var nm2: String = String(item2.get("name", "sprite_%d" % (out["rects"] as Dictionary).size()))
					(out["rects"] as Dictionary)[nm2] = rec3
			if parsed.has("meta"):
				out["meta"] = parsed["meta"]
			return out
	return out

func _rect_from_any(v: Variant) -> Rect2i:
	if v is Dictionary:
		var x: int = int((v as Dictionary).get("x", (v as Dictionary).get("left", -1)))
		var y: int = int((v as Dictionary).get("y", (v as Dictionary).get("top", -1)))
		var w: int = int((v as Dictionary).get("w", (v as Dictionary).get("width", -1)))
		var h: int = int((v as Dictionary).get("h", (v as Dictionary).get("height", -1)))
		if x >= 0 and y >= 0 and w > 0 and h > 0:
			return Rect2i(x, y, w, h)
	return Rect2i()

# ─────────────────────────────────────────────────────────────────────────────
# Query API
func get_categories() -> PackedStringArray:
	return PackedStringArray(_db.keys())

func has_category(category: String) -> bool:
	return _db.has(category)

func get_atlases(category: String) -> PackedStringArray:
	if not _db.has(category):
		return PackedStringArray()
	return PackedStringArray(_db[category].keys())

func has_atlas(category: String, atlas_name: String) -> bool:
	return _db.has(category) and _db[category].has(atlas_name)

func get_sprite_names(category: String, atlas_name: String) -> PackedStringArray:
	var atlas := _get_atlas(category, atlas_name)
	if atlas == null:
		return PackedStringArray()
	return PackedStringArray(atlas.sprites.keys())

func has_sprite(category: String, atlas_name: String, sprite_name: String) -> bool:
	var atlas := _get_atlas(category, atlas_name)
	if atlas == null:
		return false
	return atlas.sprites.has(sprite_name) or atlas.sprites.is_empty()

func get_region_rect(category: String, atlas_name: String, sprite_name: String) -> Rect2i:
	var atlas := _get_atlas(category, atlas_name)
	if atlas == null:
		return Rect2i()
	if atlas.sprites.has(sprite_name):
		return atlas.sprites[sprite_name]
	# No JSON → full image region (ensure texture is available)
	_ensure_loaded(atlas)
	if atlas.texture != null:
		return Rect2i(Vector2i.ZERO, Vector2i(atlas.texture.get_size()))
	return Rect2i()

func get_texture(category: String, atlas_name: String) -> Texture2D:
	var atlas := _get_atlas(category, atlas_name)
	if atlas != null:
		_ensure_loaded(atlas)
		return atlas.texture
	return null

func make_region_texture(category: String, atlas_name: String, sprite_name: String) -> Texture2D:
	var key: String = "%s/%s/%s/" % [category, atlas_name, sprite_name]
	if _region_cache.has(key):
		return _region_cache[key]
	var atlas := _get_atlas(category, atlas_name)
	if atlas == null:
		push_warning("AtlasManager: atlas not found: %s/%s" % [category, atlas_name])
		return null
	_ensure_loaded(atlas)
	var recti: Rect2i = get_region_rect(category, atlas_name, sprite_name)
	if recti.size == Vector2i.ZERO:
		push_warning("AtlasManager: sprite not found: %s/%s/%s" % [category, atlas_name, sprite_name])
		return null
	var at := AtlasTexture.new()
	at.atlas = atlas.texture
	at.region = Rect2(recti.position, recti.size)
	_region_cache[key] = at
	return at

func make_sprite2d(category: String, atlas_name: String, sprite_name: String) -> Sprite2D:
	var tex := make_region_texture(category, atlas_name, sprite_name)
	if tex == null: return Sprite2D.new()
	var sp := Sprite2D.new()
	sp.texture = tex
	sp.centered = true
	return sp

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

func find_sprites(pattern: String, category: String = "", atlas_name: String = "") -> Array:
	var rx := RegEx.new()
	var err := rx.compile(pattern)
	if err != OK: return []
	var results: Array = []
	for cat in _db.keys():
		if category != "" and cat != category: continue
		for atl in _db[cat].keys():
			if atlas_name != "" and atl != atlas_name: continue
			var atlas: Atlas = _db[cat][atl]
			if atlas.sprites.is_empty():
				if rx.search("_full") != null:
					results.append({"category":cat, "atlas":atl, "name":"_full"})
				continue
			for sname in atlas.sprites.keys():
				if rx.search(sname) != null:
					results.append({"category":cat, "atlas":atl, "name":sname})
	return results

# ─────────────────────────────────────────────────────────────────────────────
# Manifest preload + unload
# sprites: Array of Dictionary items; keys accepted: cat/category, atlas, name/sprite.
# If name is empty or omitted, all sprites in that atlas will be preloaded.
func preload_manifest(level_name: String, sprites: Array) -> void:
	var keys: Array = []
	for entry in sprites:
		if not (entry is Dictionary):
			continue
		var d: Dictionary = entry
		var cat: String = String(d.get("cat", d.get("category", "")))
		var atl: String = String(d.get("atlas", ""))
		var nm: String = String(d.get("name", d.get("sprite", "")))
		if cat == "" or atl == "":
			continue
		preload_atlas(cat, atl)  # ensure atlas texture is resident
		if nm == "":
			# preload all sprites in atlas
			var names: PackedStringArray = get_sprite_names(cat, atl)
			for s in names:
				var t := make_region_texture(cat, atl, s)
				if t != null:
					keys.append("%s/%s/%s/" % [cat, atl, s])
		else:
			var t2 := make_region_texture(cat, atl, nm)
			if t2 != null:
				keys.append("%s/%s/%s/" % [cat, atl, nm])
	_manifest_tags[level_name] = keys

# Remove cached region textures in this manifest; optionally unload atlas textures no longer referenced by any manifest.
func unload_manifest(level_name: String, unload_unused_atlases: bool = false) -> void:
	if not _manifest_tags.has(level_name):
		return
	var keys: Array = _manifest_tags[level_name]
	for k in keys:
		if _region_cache.has(k):
			_region_cache.erase(k)
	_manifest_tags.erase(level_name)
	if unload_unused_atlases:
		# Build a set of still-needed cat/atlas pairs from remaining manifests
		var needed: Dictionary = {}
		for lv in _manifest_tags.keys():
			var arr: Array = _manifest_tags[lv]
			for key in arr:
				var parts := String(key).split("/")
				if parts.size() >= 2:
					needed["%s/%s" % [parts[0], parts[1]]] = true
		# Unload any atlas not needed
		for cat in _db.keys():
			for atl in _db[cat].keys():
				var id := "%s/%s" % [cat, atl]
				if not needed.has(id):
					var a: Atlas = _db[cat][atl]
					a.texture = null

# ─────────────────────────────────────────────────────────────────────────────
# Memory / status report
func report_memory(verbose: bool = true) -> Dictionary:
	var total_atlases: int = 0
	var loaded_atlases: int = 0
	var approx_vram_bytes: int = 0
	var per_category: Dictionary = {}
	for cat in _db.keys():
		var c_total: int = 0
		var c_loaded: int = 0
		for atl in _db[cat].keys():
			c_total += 1
			total_atlases += 1
			var a: Atlas = _db[cat][atl]
			if a.texture != null:
				c_loaded += 1
				loaded_atlases += 1
				var sz := a.texture.get_size()
				approx_vram_bytes += int(sz.x) * int(sz.y) * 4  # RGBA8 estimate, no mipmaps
		per_category[cat] = {
			"atlases_total": c_total,
			"atlases_loaded": c_loaded
		}
	var region_cached: int = _region_cache.size()
	var out := {
		"atlases_total": total_atlases,
		"atlases_loaded": loaded_atlases,
		"region_cache_count": region_cached,
		"approx_vram_bytes": approx_vram_bytes,
		"approx_vram_mib": _bytes_to_mib(approx_vram_bytes),
		"per_category": per_category
	}
	if verbose:
		print("
[AtlasManager] Memory report")
		print("  Atlases loaded: ", loaded_atlases, " / ", total_atlases)
		print("  Region textures cached: ", region_cached)
		print("  Approx VRAM (RGBA8): ", _bytes_to_mib(approx_vram_bytes), " MiB")
		for cat in per_category.keys():
			var d: Dictionary = per_category[cat]
			print("   • ", cat, ": ", d["atlases_loaded"], "/", d["atlases_total"]) 
	return out

func _bytes_to_mib(b: int) -> float:
	return float(b) / (1024.0 * 1024.0)

func debug_print_tree() -> void:
	print("
[AtlasManager] Tree for ", root_dir)
	for cat in _db.keys():
		print("  • ", cat)
		for atl in _db[cat].keys():
			var a: Atlas = _db[cat][atl]
			var spr_count: int = a.sprites.size()
			var state: String = "[loaded]" if a.texture != null else "[lazy]"
			print("    - ", atl, " (sprites:", spr_count, ")  ", a.image_path, " ", state)
			if a.sprites.is_empty():
				print("      (no JSON; exposes a single '_full' region)")

# ─────────────────────────────────────────────────────────────────────────────
# Lazy-load helpers
func preload_category(category: String) -> void:
	if not _db.has(category): return
	for atl in _db[category].keys():
		var a: Atlas = _db[category][atl]
		_ensure_loaded(a)

func preload_atlas(category: String, atlas_name: String) -> void:
	var a := _get_atlas(category, atlas_name)
	if a != null: _ensure_loaded(a)

func unload_category(category: String) -> void:
	if not _db.has(category): return
	var tag: String = "/%s/" % category
	for key in _region_cache.keys():
		if String(key).find(tag) != -1:
			_region_cache.erase(key)
	for atl in _db[category].keys():
		var a: Atlas = _db[category][atl]
		a.texture = null  # drop reference; if nothing else uses it, VRAM is freed

func unload_atlas(category: String, atlas_name: String) -> void:
	var a := _get_atlas(category, atlas_name)
	if a == null: return
	var tag: String = "/%s/%s/" % [category, atlas_name]
	for key in _region_cache.keys():
		if String(key).find(tag) != -1:
			_region_cache.erase(key)
	a.texture = null

func _ensure_loaded(a: Atlas) -> void:
	if a.texture == null and a.image_path != "":
		var tex: Texture2D = load(a.image_path)
		if tex != null:
			a.texture = tex

# ─────────────────────────────────────────────────────────────────────────────
# Internal utils
func _get_atlas(category: String, atlas_name: String) -> Atlas:
	if not _db.has(category):
		push_warning("AtlasManager: category not found: %s" % category)
		return null
	if not _db[category].has(atlas_name):
		push_warning("AtlasManager: atlas not found: %s/%s" % [category, atlas_name])
		return null
	return _db[category][atlas_name]
