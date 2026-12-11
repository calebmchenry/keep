class_name NpcInteraction
extends Node3D

signal interacted

const GROUP := &"npc_interactions"

@export_range(0.5, 10.0, 0.1, "suffix:m") var interaction_range := 3.0
@export var enabled := false:
	set(value):
		enabled = value
		if not enabled and is_node_ready():
			_prompt.hide()

@onready var npc := get_parent() as CombatNpc
@onready var _prompt: Label3D = $Prompt


func _ready() -> void:
	add_to_group(GROUP)


func is_available_to(player: Node3D) -> bool:
	return enabled and is_visible_in_tree() and (npc == null or not npc.resources.is_dead()) \
		and get_world_3d() == player.get_world_3d() \
		and global_position.distance_squared_to(player.global_position) <= interaction_range * interaction_range


func set_prompt_visible(show_prompt: bool) -> void:
	_prompt.visible = show_prompt


func interact(player: Node3D) -> void:
	if is_available_to(player):
		interacted.emit()
