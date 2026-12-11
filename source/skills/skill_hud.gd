extends CanvasLayer

const SLOT_SCENE := preload("res://source/skills/skill_hud_slot.tscn")
const READY_BORDER := Color("6b6460")
const INACTIVE_BORDER := Color("4f4f4f")
const CAST_COLOR := Color("ffd889")
const QUEUE_COLOR := Color("9de0ce")
const AUTO_ATTACK_COLOR := Color("d3a858")
const ERROR_COLOR := Color("ffb5aa")

@export var skills: PlayerSkills
@export var aim: ProjectileAim

@onready var _bar: PanelContainer = $Panel
@onready var _health: ProgressBar = %Health
@onready var _spirit: ProgressBar = %Spirit
@onready var _stamina: ProgressBar = %Stamina
@onready var _gold: Label = %Gold
@onready var _target_panel: PanelContainer = %TargetPanel
@onready var _target: Label = %Target
@onready var _slots: HBoxContainer = %Slots
@onready var _tooltip: SkillTooltip = $SkillTooltip

var _slot_views: Array[SkillHUDSlot] = []
var _rejected_skill: SkillDefinition
var _rejection_time := 0.0


func _ready() -> void:
	for _slot in PlayerSkills.SLOT_ACTIONS:
		var view := SLOT_SCENE.instantiate() as SkillHUDSlot
		_slots.add_child(view)
		_slot_views.append(view)
	skills.cast_rejected.connect(_on_cast_rejected)
	var player := get_parent() as KeepPlayer
	if player != null:
		player.progression.gold_changed.connect(_update_gold)
		_update_gold(player.progression.gold)
		_gold.show()
	_process(0.0)


func _update_gold(total: int) -> void:
	_gold.text = "%d gold" % total


func _process(delta: float) -> void:
	_rejection_time = maxf(_rejection_time - delta, 0.0)
	var pools := skills.resources
	_update_pool(_health, pools.health, pools.max_health)
	_update_pool(_spirit, pools.spirit, pools.max_spirit)
	_update_pool(_stamina, pools.stamina, pools.max_stamina)

	var target := aim.selected_target if aim != null else null
	_target_panel.visible = target != null
	if target != null:
		_target.text = "%s  %.0f/%.0f" % [
			target.display_name, target.resources.health, target.resources.max_health,
		]
		var conditions := target.current_conditions()
		var names := ["Stunned", "Slowed", "Taunted"]
		for index in names.size():
			if conditions[index] > 0.0:
				_target.text += "  ·  %s %.1fs" % [names[index], conditions[index]]

	for slot in _slot_views.size():
		var skill := skills.loadout[slot] if slot < skills.loadout.size() else null
		_update_slot(_slot_views[slot], skill)
	_update_tooltip()


func _update_pool(bar: ProgressBar, current: float, maximum: float) -> void:
	bar.max_value = maximum
	bar.value = current


func _update_slot(view: SkillHUDSlot, skill: SkillDefinition) -> void:
	if skill == null:
		view.show_skill(null, INACTIVE_BORDER)
		return

	var remaining := skills.cooldown_remaining(skill)
	var border := READY_BORDER
	var dimmed := false
	if skills.queued_skill == skill:
		border = QUEUE_COLOR
	elif skills.active_skill == skill:
		border = CAST_COLOR
	elif _rejection_time > 0.0 and _rejected_skill == skill:
		border = ERROR_COLOR
	elif skills.auto_attack_skill == skill:
		border = AUTO_ATTACK_COLOR
	elif remaining > 0.0:
		border = INACTIVE_BORDER
	elif not skills.resources.can_spend(skill.cost_pool, skill.cost):
		border = INACTIVE_BORDER
		dimmed = true
	view.show_skill(skill, border, dimmed, remaining)


func _update_tooltip() -> void:
	if not visible or not _bar.is_visible_in_tree() or Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
		_tooltip.hide()
		return

	# Leave the skill slots transparent to input so camera drags can start or end over the bar.
	var slot := _hovered_slot(_bar.get_global_mouse_position())
	if slot == null or slot.displayed_skill == null:
		_tooltip.hide()
		return

	_tooltip.show_skill(slot.displayed_skill, slot.get_global_rect().get_center().x, _bar.get_global_rect().position.y)


func _hovered_slot(cursor: Vector2) -> SkillHUDSlot:
	for slot in _slot_views:
		if slot.is_visible_in_tree() and slot.get_global_rect().has_point(cursor):
			return slot
	return null


func _on_cast_rejected(skill: SkillDefinition, reason: PlayerSkills.Rejection) -> void:
	# The cooldown overlay already gives feedback for a cooling skill.
	if reason == PlayerSkills.Rejection.COOLDOWN and skills.cooldown_remaining(skill) > 0.0:
		return
	_rejected_skill = skill
	_rejection_time = 0.65
