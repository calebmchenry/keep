class_name SkillShop
extends CanvasLayer

signal close_requested
signal purchase_requested(slot: int)

var confirm_remotely := false

@onready var _gold: Label = %Gold
@onready var _offers: VBoxContainer = %Offers
@onready var _close: Button = %Close

var _progression: SkillProgression
var _buy_buttons: Array[Button] = []


func _ready() -> void:
	_close.pressed.connect(close_requested.emit)


func open(progression: SkillProgression) -> void:
	if _progression != progression:
		if _progression != null:
			_progression.gold_changed.disconnect(_on_gold_changed)
			for row in _offers.get_children():
				row.queue_free()
			_buy_buttons.clear()
		_progression = progression
		_progression.gold_changed.connect(_on_gold_changed)
		for slot in range(1, _progression.offers.size()):
			_add_offer(slot, _progression.offers[slot])
	_refresh_offers()
	show()
	_close.grab_focus()


func _add_offer(slot: int, skill: SkillDefinition) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 16)
	_offers.add_child(row)

	var icon := TextureRect.new()
	icon.custom_minimum_size = Vector2(56, 56)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture = skill.icon
	row.add_child(icon)

	var details := VBoxContainer.new()
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(details)

	var title := Label.new()
	title.text = "%s  ·  Key %d" % [skill.display_name, slot + 1]
	title.add_theme_font_size_override(&"font_size", 19)
	details.add_child(title)

	var description := Label.new()
	description.text = skill.description
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description.add_theme_color_override(&"font_color", Color("b5b7bf"))
	details.add_child(description)

	var buy := Button.new()
	buy.custom_minimum_size = Vector2(118, 38)
	buy.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	buy.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	buy.accessibility_name = "Buy %s" % skill.display_name
	buy.pressed.connect(_buy_skill.bind(slot))
	row.add_child(buy)
	_buy_buttons.append(buy)


func _buy_skill(slot: int) -> void:
	if not visible:
		return
	if confirm_remotely:
		purchase_requested.emit(slot)
	elif _progression.buy(slot):
		_refresh_offers()
		_close.grab_focus()


func _refresh_offers() -> void:
	_gold.text = "%d gold" % _progression.gold
	for index in _buy_buttons.size():
		var slot := index + 1
		var buy := _buy_buttons[index]
		var owned := _progression.loadout[slot] != null
		buy.text = "Learned" if owned else "Buy · %d gold" % SkillProgression.GOLD_PRICES[slot]
		buy.disabled = not _progression.can_buy(slot)


func _on_gold_changed(_total: int) -> void:
	_refresh_offers()
