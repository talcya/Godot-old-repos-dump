extends Node2D
@onready var marker_2d: Marker2D = $Marker2D
@onready var sprite_2d: Sprite2D = $Sprite2D
var category = "Balls"
var atlas = "texture_atlas"
var sprite_name = "Balls image set 41 13"

func _ready() -> void:
	AtlasManager.load_all(true)
	var categories = AtlasManager.get_categories()
	print(categories)
	
	print(AtlasManager.get_atlases("Balls"))
	#print(AtlasManager.get_sprite_names("Balls","texture_atlas"))
	var tex := AtlasManager.make_region_texture(category, atlas, sprite_name)
	var tex2d:Texture2D = AtlasManager.make_region_texture(category, atlas, sprite_name)
	print(tex2d)
	#add_child(tex2d)
	#tex2d.global_position = marker_2d.global_position
	sprite_2d.texture = tex2d
