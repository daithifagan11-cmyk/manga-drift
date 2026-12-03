extends Node3D

@onready var trunk_mesh_inst: MeshInstance3D = get_node_or_null("Trunk") as MeshInstance3D
@onready var canopy_mesh_inst: MeshInstance3D = get_node_or_null("Canopy") as MeshInstance3D

func _ready() -> void:
	if trunk_mesh_inst != null:
		trunk_mesh_inst.mesh = ForestUtils.create_oak_trunk_and_branches_mesh()
		trunk_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	if canopy_mesh_inst != null:
		canopy_mesh_inst.mesh = ForestUtils.create_oak_canopy_mesh()
		canopy_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
