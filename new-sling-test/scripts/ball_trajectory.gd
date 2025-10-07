extends Line2D

class_name BallTrajectory

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	pass # Replace with function body.


# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	pass

func update_trajectory(dir:Vector2,speed:float,gravity:float,delta:float) -> void:
	var max_points = 300
	clear_points()
	var pos: Vector2 = Vector2.ZERO
	var vel: Vector2 = dir*speed
	for i in max_points:
		add_point(pos)
		vel.y += gravity*delta
		pos += vel*delta
