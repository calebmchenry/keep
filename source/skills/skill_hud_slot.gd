class_name SkillHUDSlot
extends PanelContainer

const DIMMED_ICON := Color(0.43, 0.43, 0.43)

var displayed_skill: SkillDefinition

@onready var _icon: TextureRect = %Icon
@onready var _cooldown_cover: ColorRect = %CooldownCover
@onready var _cooldown_countdown: Label = %CooldownCountdown
@onready var _frame := get_theme_stylebox(&"panel") as StyleBoxFlat


func show_skill(skill: SkillDefinition, border: Color, dimmed := false, remaining := 0.0) -> void:
	displayed_skill = skill
	_icon.texture = skill.icon if skill != null else null
	_icon.self_modulate = DIMMED_ICON if dimmed else Color.WHITE
	if _frame.border_color != border:
		_frame.border_color = border

	_cooldown_cover.visible = skill != null and remaining > 0.0
	if _cooldown_cover.visible:
		var duration := skill.cooldown if skill.cooldown > 0.0 else remaining
		var seconds_left := minf(remaining, duration)
		var revealed_fraction := 1.0 - seconds_left / duration
		_cooldown_cover.set_instance_shader_parameter(&"revealed_fraction", revealed_fraction)

		var tenths := ceili(seconds_left * 10.0)
		if tenths < 10:
			_cooldown_countdown.text = "0.%d" % tenths
		else:
			_cooldown_countdown.text = str(ceili(seconds_left))
