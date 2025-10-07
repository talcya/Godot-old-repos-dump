extends Camera2D
# ------------------------------------------------------------------------------
# Camera2D Deluxe (Godot 4.4)
# - Smooth follow toward a pre-clamped desired position (prevents edge jitter)
# - Smooth zoom for mouse wheel & trackpad (exponential easing)
# - Accurate pinch-to-zoom on mobile (anchors zoom around pinch center so the
#   world point under your fingers doesn't drift)
# - Optional speed-based auto-zoom that yields to manual user input for a while
# - Zoom is always re-clamped against 4 Marker2D world bounds
#
# HOW TO USE
# 1) Create 4 Marker2D nodes at your left/right/top/bottom limits.
# 2) Drag them into the Inspector fields below (as NodePaths).
# 3) Put your follow target (e.g., PlayerBall) into the `camera_target` group.
# 4) Tune `deadzone_pixels`, `follow_smooth_speed`, and zoom settings to taste.
# ------------------------------------------------------------------------------

# ------------------------ Bounds (assign in Inspector) -------------------------
@export var left_marker_path: NodePath
@export var right_marker_path: NodePath
@export var top_marker_path: NodePath
@export var bottom_marker_path: NodePath

# ------------------------ Follow / movement settings ---------------------------
@export var update_in_physics: bool = true          # run on fixed or idle step
@export var use_builtin_position_smoothing: bool = false
@export_range(0.1, 30.0) var follow_smooth_speed: float = 10.0  # higher = snappier
@export var deadzone_pixels: Vector2 = Vector2(80.0, 50.0)      # no cam motion inside this box

# ------------------------ Target acquisition -----------------------------------
@export var auto_find_target: bool = true
@export var target_group_name: StringName = &"PlayerBalls"     # place your target in this group
var current_target: Node2D = null

# ------------------------ Manual zoom settings ---------------------------------
# NOTE: In Camera2D, bigger zoom values = "zoom in" (things look larger).
@export var wheel_zoom_step_fraction: float = 0.10  # 10% per wheel tick
@export var min_zoom_value: float = 0.40            # clamp lower bound
@export var max_zoom_value: float = 3.00            # clamp upper bound

# Smooth zoom: exponential easing ("k" rate). 8–14 feels good.
@export var zoom_smooth_response: float = 10.0

# When the user zooms (wheel/pinch), disable auto-zoom for this long:
@export var user_zoom_override_seconds: float = 1.25
var user_zoom_override_timer: float = 0.0

# Internal zoom animator state
var zoom_target: Vector2 = Vector2.ONE               # where we want to go
var zoom_anchor_screen: Vector2 = Vector2.ZERO       # screen point to keep stable during zoom

# ------------------------ Optional speed-based auto-zoom -----------------------
@export var enable_speed_based_zoom: bool = false
@export var speed_zoom_strength: float = 0.25        # +25% zoom at max speed
@export var speed_zoom_response: float = 6.0
@export var max_tracked_speed: float = 1400.0
var prev_target_world_pos: Vector2 = Vector2.ZERO
var have_prev_target_pos: bool = false

# ------------------------ Pinch-to-zoom (accurate) -----------------------------
# We track touch pointers -> positions so we can compute distance & center.
var touch_positions: Dictionary = {}     # int -> Vector2
var pinch_active: bool = false
var pinch_prev_distance: float = 0.0
var pinch_center_screen: Vector2 = Vector2.ZERO

# ------------------------ Cached world bounds (world units) --------------------
var world_left: float = -INF
var world_right: float = INF
var world_top: float = -INF
var world_bottom: float = INF


func _ready() -> void:
	# Choose which loop to update in.
	set_physics_process(update_in_physics)
	set_process(not update_in_physics)

	# Configure built-in smoothing if requested (we still pre-clamp desired).
	position_smoothing_enabled = use_builtin_position_smoothing
	position_smoothing_speed = follow_smooth_speed

	# Initialize zoom target to current zoom so we don't "jump" on first frame.
	zoom_target = zoom

	if auto_find_target:
		_try_pick_target_from_group()

	_update_bounds_from_markers()


func _physics_process(delta: float) -> void:
	if update_in_physics:
		_tick(delta)


func _process(delta: float) -> void:
	if not update_in_physics:
		_tick(delta)


func _tick(delta: float) -> void:
	# Count down manual-zoom override (prevents auto-zoom from fighting user)
	if user_zoom_override_timer > 0.0:
		user_zoom_override_timer -= delta

	# Reacquire target on the fly if needed
	if auto_find_target and (current_target == null or not is_instance_valid(current_target)):
		_try_pick_target_from_group()

	# 1) Compute desired camera center (drag-margin style deadzone)
	var desired_center: Vector2 = global_position
	if is_instance_valid(current_target):
		desired_center = _compute_desired_center_from_target()

	# 2) Clamp desired BEFORE smoothing (prevents jitter when close to edges)
	_update_bounds_from_markers()
	desired_center = _clamp_center_to_bounds(desired_center)

	# 3) Smooth camera center toward desired
	if use_builtin_position_smoothing:
		global_position = desired_center
	else:
		var k_follow: float = clamp(1.0 - exp(-follow_smooth_speed * delta), 0.0, 1.0)
		global_position = global_position.lerp(desired_center, k_follow)

	# 4) Optional speed-based auto zoom (disabled shortly after user zooms)
	if enable_speed_based_zoom and user_zoom_override_timer <= 0.0:
		_set_speed_zoom_target()
		# Anchor auto-zoom to screen center so the view doesn't drift oddly.
		zoom_anchor_screen = get_viewport_rect().size * 0.5

	# 5) Animate zoom smoothly toward zoom_target, anchored at zoom_anchor_screen
	_apply_anchored_zoom_smoothing(delta)


# ------------------------------------------------------------------------------
# FOLLOW / DEADZONE
# ------------------------------------------------------------------------------
func _compute_desired_center_from_target() -> Vector2:
	# Only move the camera if the target exits a rectangle (deadzone) centered on the camera.
	var offset: Vector2 = current_target.global_position - global_position
	var move_x: float = 0.0
	var move_y: float = 0.0

	if abs(offset.x) > deadzone_pixels.x:
		move_x = offset.x - sign(offset.x) * deadzone_pixels.x
	if abs(offset.y) > deadzone_pixels.y:
		move_y = offset.y - sign(offset.y) * deadzone_pixels.y

	return global_position + Vector2(move_x, move_y)


# ------------------------------------------------------------------------------
# WORLD BOUNDS (Markers)
# ------------------------------------------------------------------------------
func _update_bounds_from_markers() -> void:
	var left_mk: Marker2D = get_node_or_null(left_marker_path) as Marker2D
	var right_mk: Marker2D = get_node_or_null(right_marker_path) as Marker2D
	var top_mk: Marker2D = get_node_or_null(top_marker_path) as Marker2D
	var bottom_mk: Marker2D = get_node_or_null(bottom_marker_path) as Marker2D

	world_left = left_mk.global_position.x if left_mk else -INF
	world_right = right_mk.global_position.x if right_mk else INF
	world_top = top_mk.global_position.y if top_mk else -INF
	world_bottom = bottom_mk.global_position.y if bottom_mk else INF

	# If markers were placed swapped, normalize them.
	if world_left > world_right:
		var tmpx: float = world_left; world_left = world_right; world_right = tmpx
	if world_top > world_bottom:
		var tmpy: float = world_top; world_top = world_bottom; world_bottom = tmpy


func _clamp_center_to_bounds(center_world: Vector2) -> Vector2:
	# Clamp so the CAMERA VIEW EDGES stay inside the marker box, accounting for zoom.
	# Assumes no camera rotation (typical in 2D).
	var viewport_pixels: Vector2 = get_viewport_rect().size
	var half_view_in_world: Vector2 = (viewport_pixels / 2.0) / zoom

	var min_x: float = world_left + half_view_in_world.x
	var max_x: float = world_right - half_view_in_world.x
	var min_y: float = world_top + half_view_in_world.y
	var max_y: float = world_bottom - half_view_in_world.y

	var out: Vector2 = center_world

	# If the view is wider/taller than bounds on an axis, pin to the bounds' center on that axis.
	if min_x > max_x:
		out.x = (world_left + world_right) * 0.5
	else:
		out.x = clamp(center_world.x, min_x, max_x)

	if min_y > max_y:
		out.y = (world_top + world_bottom) * 0.5
	else:
		out.y = clamp(center_world.y, min_y, max_y)

	return out


# ------------------------------------------------------------------------------
# ZOOM: INPUT HANDLING (mouse wheel, trackpad magnify, mobile pinch)
# ------------------------------------------------------------------------------
func _unhandled_input(event: InputEvent) -> void:
	# ----- Mouse wheel (desktop) -----
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			# Wheel up = zoom in -> bigger zoom values
			_request_manual_zoom_by_factor(1.0 + wheel_zoom_step_fraction, event.position)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			# Wheel down = zoom out -> smaller zoom values
			_request_manual_zoom_by_factor(1.0 - wheel_zoom_step_fraction, event.position)

	# ----- Trackpad pinch gesture (desktop) -----
	if event is InputEventMagnifyGesture:
		var mag: InputEventMagnifyGesture = event
		var factor: float = max(0.05, mag.factor)  # >1 = zoom in, <1 = zoom out
		var anchor: Vector2 = get_viewport().get_mouse_position()  # position may not be filled on all platforms
		_request_manual_zoom_by_factor(factor, anchor)

	# ----- Touch begin/end for mobile pinch -----
	if event is InputEventScreenTouch:
		var te: InputEventScreenTouch = event
		if te.pressed:
			touch_positions[te.index] = te.position
			_maybe_start_pinch()
		else:
			touch_positions.erase(te.index)
			_check_end_pinch()

	# ----- Touch move for mobile pinch -----
	if event is InputEventScreenDrag:
		var de: InputEventScreenDrag = event
		touch_positions[de.index] = de.position
		_update_pinch_zoom()


func _request_manual_zoom_by_factor(factor: float, screen_anchor: Vector2) -> void:
	# Set a new zoom target (smoothed toward over time) and keep the anchor stable.
	var unclamped: Vector2 = zoom_target * factor
	var clamped: Vector2 = unclamped
	clamped.x = clamp(clamped.x, min_zoom_value, max_zoom_value)
	clamped.y = clamp(clamped.y, min_zoom_value, max_zoom_value)
	zoom_target = clamped

	# Keep this screen point stable during the zoom animation.
	zoom_anchor_screen = screen_anchor

	# User has control for a moment; auto-zoom should not fight them.
	user_zoom_override_timer = user_zoom_override_seconds


# ------------------------------------------------------------------------------
# ZOOM: PINCH (ACCURATE, ANCHORED)
# ------------------------------------------------------------------------------
func _maybe_start_pinch() -> void:
	if pinch_active:
		return
	if touch_positions.size() >= 2:
		# Pick two first touches in the dictionary (good enough for 2-finger pinch).
		var ids: Array = touch_positions.keys()
		var p0: Vector2 = touch_positions[ids[0]]
		var p1: Vector2 = touch_positions[ids[1]]
		pinch_prev_distance = p0.distance_to(p1)
		pinch_center_screen = (p0 + p1) * 0.5
		zoom_anchor_screen = pinch_center_screen
		pinch_active = (pinch_prev_distance > 0.0)
		# Start from current zoom as our baseline target.
		zoom_target = zoom
		# Pause auto zoom while pinching.
		user_zoom_override_timer = user_zoom_override_seconds


func _update_pinch_zoom() -> void:
	if not pinch_active:
		_maybe_start_pinch()
		if not pinch_active:
			return

	# Recompute center & distance from the two active touches.
	if touch_positions.size() < 2:
		_check_end_pinch()
		return

	var ids: Array = touch_positions.keys()
	var p0: Vector2 = touch_positions[ids[0]]
	var p1: Vector2 = touch_positions[ids[1]]
	var dist_now: float = p0.distance_to(p1)
	var center_now: Vector2 = (p0 + p1) * 0.5

	if dist_now <= 0.0 or pinch_prev_distance <= 0.0:
		return

	# How much the pinch scale changed since the last event.
	var factor: float = dist_now / pinch_prev_distance
	pinch_prev_distance = dist_now
	pinch_center_screen = center_now
	zoom_anchor_screen = center_now

	# Update zoom_target multiplicatively (smoothing is applied each frame).
	var unclamped: Vector2 = zoom_target * factor
	var clamped: Vector2 = unclamped
	clamped.x = clamp(clamped.x, min_zoom_value, max_zoom_value)
	clamped.y = clamp(clamped.y, min_zoom_value, max_zoom_value)
	zoom_target = clamped

	# Keep auto zoom paused while the user is interacting.
	user_zoom_override_timer = user_zoom_override_seconds


func _check_end_pinch() -> void:
	if touch_positions.size() < 2:
		pinch_active = false


# ------------------------------------------------------------------------------
# ZOOM: SMOOTH ANCHOR ANIMATION (applied every frame)
# ------------------------------------------------------------------------------
func _apply_anchored_zoom_smoothing(delta: float) -> void:
	# Smoothly approach zoom_target while keeping zoom_anchor_screen pinned to the
	# same world point. This avoids the "drift" feeling during zoom.
	if zoom == zoom_target:
		return

	var viewport_pixels: Vector2 = get_viewport_rect().size
	var half_view_pixels: Vector2 = viewport_pixels * 0.5
	var anchor_screen: Vector2 = zoom_anchor_screen

	# World point under the anchor BEFORE the zoom change:
	# W = (S - V/2) / Z + C
	var old_zoom: Vector2 = zoom
	var camera_center_before: Vector2 = global_position
	var world_point_under_anchor: Vector2 = (anchor_screen - half_view_pixels) / old_zoom + camera_center_before

	# Exponential easing toward target zoom
	var k_zoom: float = clamp(1.0 - exp(-zoom_smooth_response * delta), 0.0, 1.0)
	var new_zoom: Vector2 = old_zoom.lerp(zoom_target, k_zoom)

	# Clamp the instantaneous zoom just in case
	new_zoom.x = clamp(new_zoom.x, min_zoom_value, max_zoom_value)
	new_zoom.y = clamp(new_zoom.y, min_zoom_value, max_zoom_value)

	# New camera center so the same world point stays under the same screen pixel:
	# C' = W - (S - V/2) / Z'
	var camera_center_after: Vector2 = world_point_under_anchor - (anchor_screen - half_view_pixels) / new_zoom

	# Apply zoom & clamp the recomputed center against world bounds
	zoom = new_zoom
	global_position = _clamp_center_to_bounds(camera_center_after)


# ------------------------------------------------------------------------------
# AUTO-ZOOM: SPEED-BASED (optional)
# ------------------------------------------------------------------------------
func _set_speed_zoom_target() -> void:
	if not is_instance_valid(current_target):
		have_prev_target_pos = false
		return

	var current_pos: Vector2 = current_target.global_position
	var speed_world_per_sec: float = 0.0
	if have_prev_target_pos:
		var dt: float = max(get_process_delta_time(), 0.0001)
		speed_world_per_sec = (current_pos - prev_target_world_pos).length() / dt
	prev_target_world_pos = current_pos
	have_prev_target_pos = true

	# Map speed -> [0..1]
	var k: float = clamp(speed_world_per_sec / max_tracked_speed, 0.0, 1.0)
	# Compute desired zoom target (Vector2 for consistency)
	var desired_zoom: Vector2 = Vector2.ONE * (1.0 + k * speed_zoom_strength)

	# Ease our "zoom_target" toward desired_zoom so it doesn't jump.
	var t: float = clamp(1.0 - exp(-speed_zoom_response * get_process_delta_time()), 0.0, 1.0)
	zoom_target = zoom_target.lerp(desired_zoom, t)

	# Clamp target to allowed range
	zoom_target.x = clamp(zoom_target.x, min_zoom_value, max_zoom_value)
	zoom_target.y = clamp(zoom_target.y, min_zoom_value, max_zoom_value)


# ------------------------------------------------------------------------------
# TARGET MANAGEMENT
# ------------------------------------------------------------------------------
func set_target(node: Node2D) -> void:
	# Disconnect previous target's signal (if any)
	if is_instance_valid(current_target):
		if current_target.tree_exited.is_connected(_on_target_exited):
			current_target.tree_exited.disconnect(_on_target_exited)

	current_target = node

	# Hook new target
	if is_instance_valid(current_target):
		if not current_target.tree_exited.is_connected(_on_target_exited):
			current_target.tree_exited.connect(_on_target_exited)


func _on_target_exited() -> void:
	current_target = null
	have_prev_target_pos = false


func _try_pick_target_from_group() -> void:
	var nodes := get_tree().get_nodes_in_group(target_group_name)
	if nodes.size() > 0:
		var candidate := nodes[0]
		if candidate is Node2D:
			set_target(candidate)
