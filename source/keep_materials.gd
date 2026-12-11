@tool
extends Node3D

const STONE_SHADER := preload("res://source/keep_stone.gdshader")
const WALL := preload("res://assets/textures/rough_stone_block_wall_albedo.png")
const STONE := preload("res://assets/textures/stone_albedo.png")
const PAVING := preload("res://assets/textures/hewn_stone_road_albedo.png")
const MOSS := preload("res://assets/textures/moss_albedo.png")


func _ready() -> void:
	var blocks := _stone_material(WALL, STONE, Color(0.96, 0.93, 0.89), 0.34, 0.42)
	var trim := _stone_material(STONE, STONE, Color(1.08, 1.04, 0.98), 0.56, 0.16)
	var foundation := _stone_material(WALL, PAVING, Color(0.86, 0.84, 0.81), 0.34, 0.50)
	var pavers := _stone_material(STONE, PAVING, Color(1.01, 0.98, 0.91), 0.48, 0.13)
	var materials := {
		"Stone": blocks,
		"Terrace stone": blocks,
		"Dressed stone": trim,
		"Dressed limestone": trim,
		"Foundation": foundation,
		"Plinth": foundation,
		"Courtyard gravel": foundation,
		"Paving stone": pavers,
	}

	for node in find_children("*", "MeshInstance3D", true, false):
		var mesh_node := node as MeshInstance3D
		for index in range(mesh_node.mesh.get_surface_count()):
			var original := mesh_node.mesh.surface_get_material(index)
			var material_name := original.resource_name if original else ""
			if mesh_node.name.to_lower().replace(" ", "_") == "gate_approach_pavers":
				mesh_node.set_surface_override_material(index, pavers)
			elif materials.has(material_name):
				mesh_node.set_surface_override_material(index, materials[material_name])


func _stone_material(
	wall: Texture2D, top: Texture2D, tint: Color, scale: float, moss: float
) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = STONE_SHADER
	material.set_shader_parameter(&"wall", wall)
	material.set_shader_parameter(&"top", top)
	material.set_shader_parameter(&"moss", MOSS)
	material.set_shader_parameter(&"stone_tint", tint)
	material.set_shader_parameter(&"wall_scale", scale)
	material.set_shader_parameter(&"moss_strength", moss)
	return material
