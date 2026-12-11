extends Marker3D

signal popup_presented(point: Vector3, text: String, kind: Kind, lane: Vector2)

enum Kind { DAMAGE, HEALING, DODGE }

const STYLES := {
	Kind.DAMAGE: { &"prefix": "−", &"color": Color("ffe0ac"), &"font_size": 26 },
	Kind.HEALING: { &"prefix": "+", &"color": Color("a4efbb"), &"font_size": 26 },
	Kind.DODGE: { &"color": Color("c4e7ff"), &"font_size": 26 },
}
const LIFETIME := 0.8
const FADE_DELAY := 0.24
const LANES := [Vector2(30, 0), Vector2(-30, 0), Vector2(52, 24), Vector2(-52, 24)]

@export var resources: PlayerResources

var _next_lane := 0
var _last_popup_ms := -1000


func _ready() -> void:
	if resources != null:
		resources.damage_taken.connect(_show_number.bind(Kind.DAMAGE))
		resources.healing_received.connect(_show_number.bind(Kind.HEALING))
		resources.damage_dodged.connect(_show_popup.bind("Dodged", Kind.DODGE))


func _show_number(amount: float, kind: Kind) -> void:
	var value := String.num(amount, 2).trim_suffix(".0") if amount >= 0.01 else "<0.01"
	_show_popup(STYLES[kind].prefix + value, kind)


func _show_popup(popup_text: String, kind: Kind) -> void:
	var now := Time.get_ticks_msec()
	if now - _last_popup_ms >= int(LIFETIME * 1000.0):
		_next_lane = 1 if kind == Kind.HEALING else 0
	var lane: Vector2 = LANES[_next_lane]
	_next_lane = (_next_lane + 1) % LANES.size()
	_last_popup_ms = now

	var viewport := get_viewport()
	var parent := get_tree().get_first_node_in_group(&"coop_effects")
	if parent == null:
		parent = get_tree().current_scene
	if parent == null or parent.get_viewport() != viewport:
		parent = viewport
	# Keep the popup in the world after the target moves, hides, or dies.
	popup_presented.emit(global_position, popup_text, kind, lane)
	_spawn_popup.call_deferred(parent, global_position, popup_text, kind, lane)


static func _spawn_popup(
	parent: Node, origin: Vector3, popup_text: String, kind: Kind, lane: Vector2
) -> void:
	if not is_instance_valid(parent) or not parent.is_inside_tree() or parent.is_queued_for_deletion():
		return
	var style: Dictionary = STYLES[kind]
	var number := Label3D.new()
	number.text = popup_text
	number.font_size = style.font_size
	number.modulate = style.color
	number.outline_modulate = Color("191419")
	number.outline_size = 4
	number.pixel_size = 0.0019
	number.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	number.fixed_size = true
	number.offset = lane
	number.top_level = true
	number.position = origin
	parent.add_child(number)

	var end_offset := lane + Vector2(signf(lane.x) * 10.0, 34.0)
	var tween := number.create_tween().set_parallel()
	tween.tween_property(number, ^"offset", end_offset, LIFETIME) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(number, ^"modulate:a", 0.0, LIFETIME - FADE_DELAY).set_delay(FADE_DELAY)
	tween.tween_property(number, ^"outline_modulate:a", 0.0, LIFETIME - FADE_DELAY).set_delay(FADE_DELAY)
	tween.chain().tween_callback(number.queue_free)
