extends RigidBody2D
class_name PlayerBall

@onready var arrow: Sprite2D = $Ball/Arrow

var _start: Vector2 = Vector2.ZERO
var _arrow_scale_x: float = 0.0
var _arrow_scale_y: float = 0.0

const IMPULSE_MULT: float = 20.0
const IMPULSE_MAX: float = 1200.0

func _ready() -> void:
	freeze = true
	_setup()
	_start = position

func _setup() -> void:
	arrow.hide()
	_arrow_scale_x = arrow.scale.x
	_arrow_scale_y = arrow.scale.y

func _update_arrow_scale(direction) -> void:
	print("direction--",str(direction))
	print("direction length--",str(direction))
	print("angle--",str((_start - position).angle()))
	var imp_len:float = _calculate_impulse(direction).length()
	var perc:float = clamp(imp_len/IMPULSE_MAX, 0.0, 1.0)
	arrow.scale.x = lerp(_arrow_scale_x,_arrow_scale_x*2,perc)
	arrow.scale.y = lerp(_arrow_scale_y,_arrow_scale_x*1.5,perc)
	arrow.rotation = (_start - position).angle()

func _calculate_impulse(direction) -> Vector2:
	return direction*IMPULSE_MULT

func throw_ball() -> void:
	freeze = false

func _on_sleeping_state_changed() -> void:
	if sleeping:
		SignalHub._on_ball_queue_free.emit()
		queue_free()
