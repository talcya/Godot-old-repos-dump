extends Node

@onready var root: Control = $".."
@onready var tree: Tree = $"../HSplit/Left/Tree"
@onready var reload_btn: Button = $"../HSplit/Left/Header/Reload"
@onready var search_box: LineEdit = $"../HSplit/Left/Header/Search"
@onready var manifest_btn: Button = $"../HSplit/Left/Header/ManifestBtn"
@onready var mem_refresh_btn: Button = $"../HSplit/Left/Header/MemRefresh"
@onready var grid_scroll: ScrollContainer = $"../HSplit/Middle"
@onready var grid: GridContainer = $"../HSplit/Middle/Grid"
@onready var zoom: HSlider = $"../HSplit/Right/Preview/PreviewVBox/Zoom"
@onready var preview_tex: TextureRect = $"../HSplit/Right/Preview/PreviewVBox/PreviewBG/PreviewTex"
@onready var info: RichTextLabel = $"../HSplit/Right/Preview/PreviewVBox/Info"
@onready var mem_refresh_btn2: Button = $"../HSplit/Right/MemPanel/MemVBox/MemHeader/MemRefresh2"
@onready var mem_stats: RichTextLabel = $"../HSplit/Right/MemPanel/MemVBox/MemStats"
@onready var mem_tree: Tree = $"../HSplit/Right/MemPanel/MemVBox/MemTree"

var _thumb_size: int = 88
var _current_category: String = ""
var _current_atlas: String = ""

# Simple inline manifest editor (Window) built in code to avoid extra .tscn
var _manifest_win: Window = null
var _manifest_level: LineEdit = null
var _manifest_text: TextEdit = null

func _ready() -> void:
	reload_btn.pressed.connect(_on_reload)
	search_box.text_changed.connect(_on_search_changed)
	manifest_btn.pressed.connect(_open_manifest)
	mem_refresh_btn.pressed.connect(_refresh_memory_panel)
	mem_refresh_btn2.pressed.connect(_refresh_memory_panel)
	zoom.value_changed.connect(_on_zoom_changed)
	tree.item_selected.connect(_on_tree_selected)

	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	grid_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.resized.connect(_update_grid_columns)
	call_deferred("_update_grid_columns")

	build_tree()
	_refresh_memory_panel()

func _update_grid_columns() -> void:
	var usable_w: float = max(1.0, float(grid.get_rect().size.x))
	var col: int = max(2, int(usable_w / (float(_thumb_size) + 90.0)))
	grid.columns = col

func _on_reload() -> void:
	AtlasManager.load_all(true)
	build_tree()
	populate_grid()
	_refresh_memory_panel()

func _on_search_changed(_t: String) -> void:
	populate_grid()

func _on_zoom_changed(v: float) -> void:
	if preview_tex.texture != null:
		preview_tex.custom_minimum_size = preview_tex.texture.get_size() * v

func build_tree() -> void:
	tree.clear()
	var root_item: TreeItem = tree.create_item()
	for cat in AtlasManager.get_categories():
		var cat_item: TreeItem = tree.create_item(root_item)
		cat_item.set_text(0, cat)
		cat_item.set_metadata(0, {"cat": cat, "atlas": ""})
		for atl in AtlasManager.get_atlases(cat):
			var atl_item: TreeItem = tree.create_item(cat_item)
			atl_item.set_text(0, atl)
			atl_item.set_metadata(0, {"cat": cat, "atlas": atl})
	_expand_tree()

func _expand_tree() -> void:
	var r: TreeItem = tree.get_root()
	if r:
		_expand_item_recursive(r)

func _expand_item_recursive(item: TreeItem) -> void:
	item.collapsed = false
	var child: TreeItem = item.get_first_child()
	while child:
		_expand_item_recursive(child)
		child = child.get_next()

func _on_tree_selected() -> void:
	var item: TreeItem = tree.get_selected()
	if item == null:
		return
	var md: Variant = item.get_metadata(0)
	if md == null or not (md is Dictionary):
		return
	var d: Dictionary = md as Dictionary
	var cat: String = String(d.get("cat", ""))
	var atl: String = String(d.get("atlas", ""))
	if atl == "":
		_select_first_atlas_under(item)
		return
	_current_category = cat
	_current_atlas = atl
	populate_grid()

func _select_first_atlas_under(item: TreeItem) -> void:
	var child: TreeItem = item.get_first_child()
	while child:
		var md: Variant = child.get_metadata(0)
		if md != null and (md is Dictionary):
			var d: Dictionary = md as Dictionary
			var atl: String = String(d.get("atlas", ""))
			if atl != "":
				child.select(0)
				tree.scroll_to_item(child)
				return
		child = child.get_next()

func populate_grid() -> void:
	for c in grid.get_children():
		c.queue_free()
	await get_tree().process_frame
	if _current_category == "" or _current_atlas == "":
		return
	var names: PackedStringArray = AtlasManager.get_sprite_names(_current_category, _current_atlas)
	var pattern: String = search_box.text.strip_edges()
	if pattern != "":
		var results: Array = AtlasManager.find_sprites(pattern, _current_category, _current_atlas)
		var set: Dictionary = {}
		for r in results:
			set[r["name"]] = true
		var filtered: PackedStringArray = []
		for n in names:
			if set.has(n):
				filtered.append(n)
		names = filtered
	for name in names:
		var tex: Texture2D = AtlasManager.make_region_texture(_current_category, _current_atlas, name)
		if tex == null:
			continue
		var vb: VBoxContainer = VBoxContainer.new()
		vb.custom_minimum_size = Vector2(_thumb_size + 8, _thumb_size + 28)
		vb.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		var tr: TextureRect = TextureRect.new()
		tr.expand_mode = TextureRect.EXPAND_FIT_WIDTH
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.custom_minimum_size = Vector2(_thumb_size, _thumb_size)
		tr.texture = tex
		tr.tooltip_text = name
		tr.gui_input.connect(func (e: InputEvent):
			if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
				_show_preview(name)
		)
		var lbl: Label = Label.new()
		lbl.text = name
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vb.add_child(tr)
		vb.add_child(lbl)
		grid.add_child(vb)

func _show_preview(name: String) -> void:
	var tex: Texture2D = AtlasManager.make_region_texture(_current_category, _current_atlas, name)
	if tex == null:
		return
	preview_tex.texture = tex
	zoom.value = 2.0
	preview_tex.custom_minimum_size = tex.get_size() * zoom.value
	var rect: Rect2i = AtlasManager.get_region_rect(_current_category, _current_atlas, name)
	info.text = "[b]Sprite:[/b] %s\n[b]Atlas:[/b] %s\n[b]Category:[/b] %s\n[b]Rect:[/b] %s" % [name, _current_atlas, _current_category, str(rect)]

# ─────────────────────────────────────────
# Memory panel
func _refresh_memory_panel() -> void:
	var rep: Dictionary = AtlasManager.report_memory(false)
	var atl_loaded: int = int(rep.get("atlases_loaded", 0))
	var atl_total: int = int(rep.get("atlases_total", 0))
	var region_cnt: int = int(rep.get("region_cache_count", 0))
	var vram_mib: float = float(rep.get("approx_vram_mib", 0.0))
	mem_stats.text = "[b]Atlases:[/b] %d / %d    [b]Regions cached:[/b] %d    [b]VRAM≈[/b] %.2f MiB" % [atl_loaded, atl_total, region_cnt, vram_mib]
	# Fill tree per category
	mem_tree.clear()
	var root_item: TreeItem = mem_tree.create_item()
	mem_tree.set_column_titles_visible(true)
	mem_tree.set_column_title(0, "Category")
	mem_tree.set_column_title(1, "Loaded/Total")
	var per: Dictionary = rep.get("per_category", {})
	for cat in per.keys():
		var d: Dictionary = per[cat]
		var it: TreeItem = mem_tree.create_item(root_item)
		it.set_text(0, String(cat))
		it.set_text(1, "%d / %d" % [int(d.get("atlases_loaded",0)), int(d.get("atlases_total",0))])

# ─────────────────────────────────────────
# Manifest window
func _open_manifest() -> void:
	if _manifest_win == null:
		_manifest_win = Window.new()
		_manifest_win.title = "Preload Manifest"
		_manifest_win.size = Vector2i(560, 420)
		root.add_child(_manifest_win)
		var vb: VBoxContainer = VBoxContainer.new()
		vb.anchor_right = 1.0
		vb.anchor_bottom = 1.0
		vb.offset_left = 8
		vb.offset_top = 8
		vb.offset_right = -8
		vb.offset_bottom = -8
		_manifest_win.add_child(vb)
		var hb1: HBoxContainer = HBoxContainer.new()
		vb.add_child(hb1)
		var lvl_lbl: Label = Label.new()
		lvl_lbl.text = "Level name:"; hb1.add_child(lvl_lbl)
		_manifest_level = LineEdit.new(); _manifest_level.size_flags_horizontal = Control.SIZE_EXPAND_FILL; hb1.add_child(_manifest_level)
		var hint: RichTextLabel = RichTextLabel.new(); hint.fit_content = true; hint.bbcode_enabled = true
		hint.text = "Paste JSON array of entries: [code]{\"category\":\"Balls\", \"atlas\":\"texture_atlas\", \"name\":\"Balls_image_set_1\"}[/code].\nOmit [code]name[/code] to preload whole atlas."
		vb.add_child(hint)
		_manifest_text = TextEdit.new(); _manifest_text.custom_minimum_size = Vector2(0, 240)
		_manifest_text.text = "[\n  {\"category\":\"Balls\", \"atlas\":\"texture_atlas\"},\n  {\"category\":\"Slingshots\", \"atlas\":\"slingshots\", \"name\":\"slingshot_1\"}\n]"
		vb.add_child(_manifest_text)
		var hb2: HBoxContainer = HBoxContainer.new(); vb.add_child(hb2)
		var use_sel: Button = Button.new(); use_sel.text = "Use Current Atlas"; hb2.add_child(use_sel)
		var preload_btn: Button = Button.new(); preload_btn.text = "Preload"; hb2.add_child(preload_btn)
		var unload_btn: Button = Button.new(); unload_btn.text = "Unload"; hb2.add_child(unload_btn)
		var close_btn: Button = Button.new(); close_btn.text = "Close"; hb2.add_child(close_btn)
		use_sel.pressed.connect(_manifest_use_selected)
		preload_btn.pressed.connect(_manifest_do_preload)
		unload_btn.pressed.connect(_manifest_do_unload)
		close_btn.pressed.connect(func(): _manifest_win.hide())
	_manifest_win.popup_centered()

func _manifest_use_selected() -> void:
	if _current_category == "" or _current_atlas == "":
		return
	_manifest_text.text = "[\n  {\"category\":\"%s\", \"atlas\":\"%s\"}\n]" % [_current_category, _current_atlas]

func _parse_manifest_text() -> Array:
	var txt: String = _manifest_text.text
	var parsed: Variant = JSON.parse_string(txt)
	if parsed is Array:
		return parsed
	return []

func _manifest_do_preload() -> void:
	var lvl: String = _manifest_level.text.strip_edges()
	if lvl == "": lvl = "Default"
	var arr: Array = _parse_manifest_text()
	if arr.is_empty():
		return
	AtlasManager.preload_manifest(lvl, arr)
	_refresh_memory_panel()

func _manifest_do_unload() -> void:
	var lvl: String = _manifest_level.text.strip_edges()
	if lvl == "": lvl = "Default"
	AtlasManager.unload_manifest(lvl, true)
	_refresh_memory_panel()
