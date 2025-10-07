extends CharacterBody2D

const SPEED = 1200.0
const JUMP_VELOCITY = -400.0
const GRAVITY = 1000.0

var direction:Vector2 = Vector2.ZERO

const BALL_TRAJECTORY = preload("res://scenes/ballTrajectory.tscn")
var ball_traj

func _ready() -> void:
	ball_traj = BALL_TRAJECTORY.instantiate()
	velocity = direction * SPEED

func _physics_process(delta: float) -> void:
	print(direction)
	ball_traj.update_trajectory()
	velocity.y += GRAVITY * delta
	var collusion = move_and_collide(velocity*delta)
	if not collusion: return
	
	velocity = velocity.bounce(collusion.get_normal()) * 0.9
	
