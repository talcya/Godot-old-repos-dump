extends Node2D

@onready var path_follow_2d: PathFollow2D = $Path2D/PathFollow2D
const BUCKET = preload("res://scenes/Bucket.tscn")

func _ready() -> void:
	var new_bucket = BUCKET.instantiate()
	path_follow_2d.add_child(new_bucket)
	new_bucket.rotate(-1)
	path_follow_2d.rotates = false

func _process(delta: float) -> void:
	path_follow_2d.progress += 1
