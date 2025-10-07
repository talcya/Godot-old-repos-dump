extends Node

@onready var root: Control = $".."
@onready var tree: Tree = $"../HSplit/Left/Tree"
@onready var reload_btn: Button = $"../HSplit/Left/Header/Reload"
@onready var search_box: LineEdit = $"../HSplit/Left/Header/Search"
@onready var grid_scroll: ScrollContainer = $"../HSplit/Middle"
@onready var grid: GridContainer = $"../HSplit/Middle/Grid"
#@onready var zoom: HSlider = $"../HSplit/Right/Preview/PreviewVBox/Zoom"
#@onready var preview_tex: TextureRect = $"../HSplit/Right/Preview/PreviewVBox/PreviewBG/PreviewTex"
#@onready var info: RichTextLabel = $"../HSplit/Right/Preview/PreviewVBox/Info"

@onready var zoom: HSlider = $"../PreviewVBox/Zoom"
@onready var preview_tex: TextureRect = $"../PreviewVBox/PreviewBG/PreviewTex"
@onready var info: RichTextLabel = $"../PreviewVBox/Info"



var _thumb_size: int = 88
var _current_category: String = ""
var _current_atlas: String = ""

func _ready() -> void:
	reload_btn.pressed.connect(_on_reload)
	search_box.text_changed.connect(_on_search_changed)
	zoom.value_changed.connect(_on_zoom_changed)
	tree.item_selected.connect(_on_tree_selected) # connect once here

	# Loosen up the UI spacing for 1280x720
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	grid_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	
	# Make columns responsive to width
	root.resized.connect(_update_grid_columns)
	call_deferred("_update_grid_columns")

	build_tree()

func _update_grid_columns() -> void:
	# Make everything explicitly typed to satisfy warnings-as-errors
	var usable_w: float = max(1.0, float(grid.get_rect().size.x))
	var denom: float = float(_thumb_size) + 90.0
	var cols_f: float = usable_w / denom
	var col: int = max(2, int(floor(cols_f)))
	grid.columns = col


func _on_reload() -> void:
	AtlasManager.load_all(true)
	build_tree()
	populate_grid()

func _on_search_changed(_t: String) -> void:
	populate_grid()
	

func _on_zoom_changed(v: float) -> void:
	if preview_tex.texture != null:
		preview_tex.custom_minimum_size = preview_tex.texture.get_size() * v

func build_tree() -> void:
	tree.clear()
	var root_item := tree.create_item()
	for cat in AtlasManager.get_categories():
		var cat_item := tree.create_item(root_item)
		cat_item.set_text(0, cat)
		# Give category items metadata too (atlas empty) so selection is safe
		cat_item.set_metadata(0, {"cat": cat, "atlas": ""})
		for atl in AtlasManager.get_atlases(cat):
			var atl_item := tree.create_item(cat_item)
			atl_item.set_text(0, atl)
			atl_item.set_metadata(0, {"cat": cat, "atlas": atl})
	_expand_tree()

func _expand_tree() -> void:
	var r := tree.get_root()
	if r:
		_expand_item_recursive(r)

func _expand_item_recursive(item: TreeItem) -> void:
	item.collapsed = false
	var child := item.get_first_child()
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
				child.select(0)            # TreeItem selects itself
				tree.scroll_to_item(child)
				call_deferred("_on_tree_selected")
				#_on_tree_selected()
				return
		child = child.get_next()


func populate_grid() -> void:
	# clear old
	for c in grid.get_children():
		c.queue_free()
	await get_tree().process_frame
	
	if _current_category == "" or _current_atlas == "":
		return
	var names := AtlasManager.get_sprite_names(_current_category, _current_atlas)
	var pattern := search_box.text.strip_edges()
	if pattern != "":
		var results := AtlasManager.find_sprites(pattern, _current_category, _current_atlas)
		var set := {}
		for r in results:
			set[r["name"]] = true
		var filtered: PackedStringArray = []
		for n in names:
			if set.has(n):
				filtered.append(n)
		names = filtered
	
	for name in names:
		var tex := AtlasManager.make_region_texture(_current_category, _current_atlas, name)
		if tex == null:
			continue
		var vb := VBoxContainer.new()
		vb.custom_minimum_size = Vector2(_thumb_size + 8, _thumb_size + 28)
		vb.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		var tr := TextureRect.new()
		tr.expand_mode = TextureRect.EXPAND_FIT_WIDTH
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.custom_minimum_size = Vector2(_thumb_size, _thumb_size)
		tr.texture = tex
		tr.tooltip_text = name
		tr.gui_input.connect(func (e: InputEvent):
			if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
				_show_preview(name)
		)
		var lbl := Label.new()
		lbl.text = name
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vb.add_child(tr)
		vb.add_child(lbl)
		grid.add_child(vb)


func _show_preview(name: String) -> void:
	var tex := AtlasManager.make_region_texture(_current_category, _current_atlas, name)
	if tex == null:
		return
	preview_tex.texture = tex
	zoom.value = 2.0
	preview_tex.custom_minimum_size = tex.get_size() * zoom.value
	var rect := AtlasManager.get_region_rect(_current_category, _current_atlas, name)
	info.text = "[b]Sprite:[/b] %s\n[b]Atlas:[/b] %s\n[b]Category:[/b] %s\n[b]Rect:[/b] %s" % [name, _current_atlas, _current_category, str(rect)]
