extends Node2D
@onready var left_string: Line2D = $Sprite2D/Left_String
@onready var right_string: Line2D = $Sprite2D/Right_String
@onready var slingshot_center: Marker2D = $Sprite2D/CenterOfSlingshot
@onready var power: Label = $"../CanvasLayer/MarginContainer/VBoxContainer/POWER"

const MAX_SLING_DISTANCE = 200.00
const IMPULSE_MULTIPLIER: float = 10.00

var center:Vector2 = Vector2.ZERO
var ball_state:StatesManager.BallState

var Ball = preload("res://scenes/PlayerBall.tscn")
var PlayerBalls:Array

func _ready() -> void:
	call_deferred("instantiate_ball")
	center = slingshot_center.global_position
	_set_sling_position(center)
	

func _process(delta: float) -> void:
	return_cleaned_balls_list()
	if Input.is_action_pressed("left_mouse_button"):
		_handle_drag()
		if PlayerBalls.size() >0 and PlayerBalls[0] !=null :
			PlayerBalls[0].position = left_string.points[1]
	elif Input.is_action_just_released("left_mouse_button"):
		call_deferred("_launch_ball")
		_set_sling_position(center)
	if PlayerBalls.size() < 1:
		call_deferred("instantiate_ball")

func _handle_drag() -> void:
	var glb_pos = get_global_mouse_position()
	var direction = glb_pos - center
	if direction.length() > MAX_SLING_DISTANCE:
		direction = direction.normalized() * MAX_SLING_DISTANCE
	var new_pos = direction + center
	_set_sling_position(new_pos)

	power.text = str(snapped(direction.length(),0.01))
	
	
	call_deferred("_handl_ball_arrow",new_pos)

func _handl_ball_arrow(direction) -> void:
	if PlayerBalls.size()>0:
		if PlayerBalls[0] != null:
			PlayerBalls[0].arrow.show()
			PlayerBalls[0]._update_arrow_scale(direction)

func _set_sling_position(pos:Vector2) -> void:
	left_string.points[1] = to_local(pos)
	right_string.points[1] = to_local(pos)
	
func _set_ball_position(ball:PlayerBall) -> void:
	ball.position = left_string.points[1]

func instantiate_ball() -> void:
	var new_ball = Ball.instantiate()
	new_ball.global_position = left_string.points[1]
	PlayerBalls.append(new_ball)
	add_child(new_ball)
	new_ball.add_to_group("PlayerBalls")

func return_cleaned_balls_list() -> void:
	PlayerBalls = PlayerBalls.filter(func(item): return item != null)

func _launch_ball() -> void:
	print(PlayerBalls)
	print(PlayerBalls.size())
	if PlayerBalls.size() > 0:
		print("hello")
		if PlayerBalls[0] != null:
			print("I M HIT")
			var current_pos = get_global_mouse_position() - center
			var new_ball = PlayerBalls[0]
			new_ball.arrow.hide()
			new_ball.throw_ball()
			new_ball.apply_central_impulse(-current_pos*IMPULSE_MULTIPLIER)
			
			
	return_cleaned_balls_list()
	
#left_mouse_button
