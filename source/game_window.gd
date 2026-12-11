extends Node


func _ready() -> void:
	if DisplayServer.get_name() != "macOS":
		return
	var window := get_window()
	if window.mode != Window.MODE_WINDOWED or window.is_embedded():
		return

	var screen := window.current_screen
	var usable := DisplayServer.screen_get_usable_rect(screen)
	var default_size := Vector2i(
		ProjectSettings.get_setting("display/window/size/window_width_override"),
		ProjectSettings.get_setting("display/window/size/window_height_override")
	)
	# Leave custom launch geometry alone. macOS may round the initial frame to whole points.
	if (window.size - default_size).length() > 2.0 \
			or (window.position + window.size / 2 - usable.get_center()).length() > 2.0:
		return

	# macOS reports window sizes in backing pixels. Start at the same size in points on Retina.
	var fit := Vector2(usable.size) * 0.9 / Vector2(window.size)
	var scale := minf(DisplayServer.screen_get_scale(screen), minf(fit.x, fit.y))
	window.size = Vector2i((Vector2(window.size) * scale).round())
	window.position = usable.get_center() - window.size / 2
