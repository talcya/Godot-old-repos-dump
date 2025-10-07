# AtlasBrowser.gd
# This script manages the UI and logic for browsing and previewing atlas images in a Godot project.
# It connects UI elements, handles user interactions, and communicates with AtlasManager to display sprite thumbnails and previews.

extends Node

# --- UI Node References ---
@onready var root: Control = $".." # Reference to the root Control node, used for resizing and layout.
@onready var tree: Tree = $"../HSplit/Left/Tree" # Tree UI element for displaying atlas categories and atlases.
@onready var reload_btn: Button = $"../HSplit/Left/Header/Reload" # Button to reload atlas data.
@onready var search_box: LineEdit = $"../HSplit/Left/Header/Search" # LineEdit for searching sprite names.
@onready var grid_scroll: ScrollContainer = $"../HSplit/Middle" # ScrollContainer for the grid of sprite thumbnails.
@onready var grid: GridContainer = $"../HSplit/Middle/Grid" # GridContainer to hold sprite thumbnail widgets.
@onready var zoom: HSlider = $"../HSplit/Right/Preview/PreviewVBox/Zoom" # Slider to control preview zoom level.
@onready var preview_tex: TextureRect = $"../HSplit/Right/Preview/PreviewVBox/PreviewBG/PreviewTex" # TextureRect for displaying the selected sprite preview.
@onready var info: RichTextLabel = $"../HSplit/Right/Preview/PreviewVBox/Info" # RichTextLabel to show info about the selected sprite.

# --- Internal State Variables ---
var _thumb_size: int = 88 # Default thumbnail size for sprite previews in the grid.
var _current_category: String = "" # Currently selected atlas category.
var _current_atlas: String = "" # Currently selected atlas name.

# Called when the node is added to the scene.
func _ready() -> void:
	# Connect UI signals to their respective handlers.
	reload_btn.pressed.connect(_on_reload) # Reload button triggers atlas reload.
	search_box.text_changed.connect(_on_search_changed) # Search box triggers grid filtering.
	zoom.value_changed.connect(_on_zoom_changed) # Zoom slider changes preview size.
	tree.item_selected.connect(_on_tree_selected) # Tree selection triggers grid population.

	# Set initial grid layout and spacing for thumbnails.
	grid.columns = 5 # Default number of columns.
	grid.add_theme_constant_override("h_separation", 8) # Horizontal spacing between thumbnails.
	grid.add_theme_constant_override("v_separation", 8) # Vertical spacing between thumbnails.
	grid_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED # Disable horizontal scrolling.

	# Make grid columns responsive to window width.
	root.resized.connect(_update_grid_columns) # Update columns when window is resized.
	call_deferred("_update_grid_columns") # Defer initial column update to next frame.

	build_tree() # Build the atlas/category tree UI.

# Dynamically updates the number of grid columns based on available width.
func _update_grid_columns() -> void:
	var usable_w: float = max(1.0, float(grid.get_rect().size.x)) # Get grid width, ensure minimum of 1.
	var denom: float = float(_thumb_size) + 90.0 # Calculate denominator for column sizing.
	var cols_f: float = usable_w / denom # Calculate float column count.
	var col: int = max(2, int(floor(cols_f))) # Ensure at least 2 columns.
	grid.columns = col # Set grid column count.

# Handler for reload button press; reloads atlas data and repopulates UI.
func _on_reload() -> void:
	AtlasManager.load_all(true) # Reload all atlas data.
	build_tree() # Rebuild the tree UI.
	populate_grid() # Repopulate the grid with thumbnails.

# Handler for search box text change; filters grid thumbnails.
func _on_search_changed(_t: String) -> void:
	populate_grid() # Repopulate grid based on search pattern.

# Handler for zoom slider change; updates preview image size.
func _on_zoom_changed(v: float) -> void:
	if preview_tex.texture != null: # Only update if a texture is loaded.
		preview_tex.custom_minimum_size = preview_tex.texture.get_size() * v # Scale preview by zoom value.

# Builds the atlas/category tree UI from AtlasManager data.
func build_tree() -> void:
	tree.clear() # Remove existing tree items.
	var root_item := tree.create_item() # Create root tree item.
	for cat in AtlasManager.get_categories(): # Iterate over atlas categories.
		var cat_item := tree.create_item(root_item) # Create category item.
		cat_item.set_text(0, cat) # Set category name.
		cat_item.set_metadata(0, {"cat": cat, "atlas": ""}) # Store category metadata.
		for atl in AtlasManager.get_atlases(cat): # Iterate over atlases in category.
			var atl_item := tree.create_item(cat_item) # Create atlas item.
			atl_item.set_text(0, atl) # Set atlas name.
			atl_item.set_metadata(0, {"cat": cat, "atlas": atl}) # Store atlas metadata.
	_expand_tree() # Expand all tree items for visibility.

# Expands all items in the tree recursively.
func _expand_tree() -> void:
	var r := tree.get_root() # Get root tree item.
	if r:
		_expand_item_recursive(r) # Recursively expand all children.

# Recursively expands a tree item and its children.
func _expand_item_recursive(item: TreeItem) -> void:
	item.collapsed = false # Expand this item.
	var child := item.get_first_child() # Get first child.
	while child:
		_expand_item_recursive(child) # Expand child recursively.
		child = child.get_next() # Move to next sibling.

# Handler for tree item selection; updates current category/atlas and repopulates grid.
func _on_tree_selected() -> void:
	var item: TreeItem = tree.get_selected() # Get selected tree item.
	if item == null:
		return

	var md: Variant = item.get_metadata(0) # Get item metadata.
	if md == null or not (md is Dictionary):
		return
	var d: Dictionary = md as Dictionary # Cast metadata to Dictionary.

	var cat: String = String(d.get("cat", "")) # Extract category.
	var atl: String = String(d.get("atlas", "")) # Extract atlas.
	if atl == "":
		_select_first_atlas_under(item) # If no atlas selected, select first child atlas.
		return

	_current_category = cat # Update current category.
	_current_atlas = atl # Update current atlas.
	populate_grid() # Repopulate grid with thumbnails.

# Selects the first atlas under a category tree item.
func _select_first_atlas_under(item: TreeItem) -> void:
	var child: TreeItem = item.get_first_child() # Get first child item.
	while child:
		var md: Variant = child.get_metadata(0) # Get child metadata.
		if md != null and (md is Dictionary):
			var d: Dictionary = md as Dictionary
			var atl: String = String(d.get("atlas", ""))
			if atl != "":
				child.select(0) # Select child atlas item.
				tree.scroll_to_item(child) # Scroll tree to selected item.
				_on_tree_selected() # Trigger selection handler.
				return
		child = child.get_next() # Move to next sibling.

# Populates the grid with sprite thumbnails based on current category/atlas and search pattern.
func populate_grid() -> void:
	# Remove existing grid children (thumbnails).
	for c in grid.get_children():
		c.queue_free()
	await get_tree().process_frame # Wait for frame to finish before adding new items.

	if _current_category == "" or _current_atlas == "":
		return # Do nothing if no category/atlas selected.
	var names := AtlasManager.get_sprite_names(_current_category, _current_atlas) # Get sprite names.
	var pattern := search_box.text.strip_edges() # Get search pattern.
	if pattern != "":
		var results := AtlasManager.find_sprites(pattern, _current_category, _current_atlas) # Find matching sprites.
		var set := {} # Set for fast lookup.
		for r in results:
			set[r["name"]] = true
		var filtered: PackedStringArray = [] # Filtered sprite names.
		for n in names:
			if set.has(n):
				filtered.append(n)
		names = filtered # Use filtered names.

	for name in names: # Iterate over sprite names.
		var tex := AtlasManager.make_region_texture(_current_category, _current_atlas, name) # Get sprite texture.
		if tex == null:
			continue # Skip if texture not found.
		var vb := VBoxContainer.new() # Create container for thumbnail and label.
		vb.custom_minimum_size = Vector2(_thumb_size + 8, _thumb_size + 28) # Set container size.
		vb.size_flags_horizontal = Control.SIZE_SHRINK_CENTER # Center horizontally.
		var tr := TextureRect.new() # Create TextureRect for thumbnail.
		tr.expand_mode = TextureRect.EXPAND_FIT_WIDTH # Expand to fit width.
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED # Keep aspect ratio.
		tr.custom_minimum_size = Vector2(_thumb_size, _thumb_size) # Set thumbnail size.
		tr.texture = tex # Assign texture.
		tr.tooltip_text = name # Show sprite name on hover.
		tr.gui_input.connect(func (e: InputEvent): # Connect mouse input for preview.
			if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
				_show_preview(name) # Show preview on left click.
		)
		var lbl := Label.new() # Create label for sprite name.
		lbl.text = name # Set label text.
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER # Center label text.
		vb.add_child(tr) # Add thumbnail to container.
		vb.add_child(lbl) # Add label to container.
		grid.add_child(vb) # Add container to grid.

# Shows a preview of the selected sprite in the preview panel.
func _show_preview(name: String) -> void:
	var tex := AtlasManager.make_region_texture(_current_category, _current_atlas, name) # Get sprite texture.
	if tex == null:
		return # Do nothing if texture not found.
	preview_tex.texture = tex # Set preview texture.
	zoom.value = 2.0 # Set default zoom value.
	preview_tex.custom_minimum_size = tex.get_size() * zoom.value # Scale preview by zoom.
	var rect := AtlasManager.get_region_rect(_current_category, _current_atlas, name) # Get sprite region rect.
	info.text = "[b]Sprite:[/b] %s\n[b]Atlas:[/b] %s\n[b]Category:[/b] %s\n[b]Rect:[/b] %s" % [name, _current_atlas, _current_category, str(rect)] # Display sprite info.
