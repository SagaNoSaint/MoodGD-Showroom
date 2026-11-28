extends Node3D

@export_group("Trophy Lighting")
@export_range(0.0, 20.0, 0.1) var spot_energy: float = 7.5:
	set(v):
		spot_energy = v
		_apply()
@export_range(0.0, 2.0, 0.01) var rim_energy: float = 0.35:
	set(v):
		rim_energy = v
		_apply()
@export_range(0.0, 1.5, 0.01) var ambient_energy: float = 0.32:
	set(v):
		ambient_energy = v
		_apply()
@export var single_key_light: bool = false:
	set(v):
		single_key_light = v
		_apply()

func _ready() -> void:
	_apply()

func _apply() -> void:
	if not is_inside_tree():
		return
	var spot := get_node_or_null("TrophySpot") as SpotLight3D
	if spot != null:
		spot.light_energy = spot_energy
	var rim := get_node_or_null("RimFill") as DirectionalLight3D
	if rim != null:
		rim.light_energy = rim_energy
		rim.visible = not single_key_light
	var env_node := get_node_or_null("WorldEnvironment") as WorldEnvironment
	if env_node != null and env_node.environment != null:
		env_node.environment.ambient_light_energy = ambient_energy
