class_name SkillTooltip
extends PanelContainer

const SCREEN_MARGIN := 12.0
const BAR_GAP := 13.0
const POINTER_HALF_WIDTH := 6.0
const POOL_COLORS := {
	PlayerResources.Pool.HEALTH: Color("ffacb2"),
	PlayerResources.Pool.STAMINA: Color("b5dea5"),
	PlayerResources.Pool.SPIRIT: Color("a8c9ff"),
}

@onready var _icon_frame: PanelContainer = %IconFrame
@onready var _icon: TextureRect = %SkillIcon
@onready var _name: Label = %SkillName
@onready var _cost: Label = %Cost
@onready var _activation: Label = %Activation
@onready var _recharge: Label = %Recharge
@onready var _description_rule: HSeparator = %DescriptionRule
@onready var _description: Label = %Description
@onready var _frame := get_theme_stylebox(&"panel") as StyleBoxFlat

var _skill: SkillDefinition
var _slot_center := 0.0
var _bar_top := 0.0


func _ready() -> void:
	minimum_size_changed.connect(reset_size)
	resized.connect(_place_above_bar)
	get_viewport().size_changed.connect(_place_above_bar)


func show_skill(skill: SkillDefinition, slot_center: float, bar_top: float) -> void:
	var anchor_changed := _slot_center != slot_center or _bar_top != bar_top
	_slot_center = slot_center
	_bar_top = bar_top
	if _skill != skill or not visible:
		_skill = skill
		_update_content(skill)
	if anchor_changed or not visible:
		_place_above_bar()
	show()


func _update_content(skill: SkillDefinition) -> void:
	_icon.texture = skill.icon
	_icon_frame.visible = skill.icon != null
	_name.text = skill.display_name
	var pool_name := str(PlayerResources.Pool.find_key(skill.cost_pool)).capitalize()
	_cost.text = tr("Free") if skill.cost == 0.0 else "%s %s" % [_format_number(skill.cost, 1), tr(pool_name)]
	_cost.add_theme_color_override(&"font_color",
		get_theme_color(&"font_color", &"Label") if skill.cost == 0.0 else POOL_COLORS[skill.cost_pool])
	_activation.text = tr("Instant") if skill.cast_time == 0.0 else tr("%s s") % _format_number(skill.cast_time, 2)
	_recharge.text = tr("None") if skill.cooldown == 0.0 else tr("%s s") % _format_number(skill.cooldown, 2)
	_description.text = skill.description
	_description.visible = not skill.description.is_empty()
	_description_rule.visible = _description.visible


func _format_number(value: float, precision: int) -> String:
	return String.num(value, precision).trim_suffix(".0")


func _place_above_bar() -> void:
	var bounds := get_viewport_rect().grow(-SCREEN_MARGIN)
	position = Vector2(
		clampf(_slot_center - size.x * 0.5, bounds.position.x, maxf(bounds.position.x, bounds.end.x - size.x)),
		maxf(bounds.position.y, _bar_top - BAR_GAP - size.y)
	).round()
	queue_redraw()


func _draw() -> void:
	var pointer_x := clampf(_slot_center - position.x, SCREEN_MARGIN, size.x - SCREEN_MARGIN)
	var left := Vector2(pointer_x - POINTER_HALF_WIDTH, size.y - 1.0)
	var tip := Vector2(pointer_x, size.y + 5.0)
	var right := Vector2(pointer_x + POINTER_HALF_WIDTH, size.y - 1.0)
	var points := PackedVector2Array([left, tip, right])
	draw_colored_polygon(points, _frame.bg_color)
	draw_polyline(points, _frame.border_color, 1.0, true)
