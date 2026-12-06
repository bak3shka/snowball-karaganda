extends Camera3D

const MIN_FRAMING_ASPECT := 1.38

@onready var _landscape_fov: float = fov


func _ready() -> void:
	get_viewport().size_changed.connect(_fit_viewport)
	_fit_viewport()


func _fit_viewport() -> void:
	var viewport_size := get_viewport().get_visible_rect().size
	var aspect := viewport_size.aspect()
	if not is_finite(aspect) or aspect <= 0.0:
		return

	# Preserve the horizontal framing on narrow windows by widening the vertical FOV.
	var scale_factor := maxf(1.0, MIN_FRAMING_ASPECT / aspect)
	var half_angle := deg_to_rad(_landscape_fov * 0.5)
	fov = rad_to_deg(atan(tan(half_angle) * scale_factor)) * 2.0
