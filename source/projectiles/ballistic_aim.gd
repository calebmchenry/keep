class_name BallisticAim
extends RefCounted


## Returns the launch velocity for the earliest intercept at the requested speed.
## The target keeps its current velocity and acceleration acts on the projectile.
static func intercept(
	offset: Vector3, target_velocity: Vector3, acceleration: Vector3, speed: float, lifetime: float
) -> Vector3:
	# Squaring |offset + target_velocity * t - acceleration * t² / 2| = speed * t
	# gives a quartic. Split it at its stationary points to find even shallow roots.
	var half_acceleration := -acceleration * 0.5
	var a := half_acceleration.length_squared()
	var b := 2.0 * half_acceleration.dot(target_velocity)
	var c := target_velocity.length_squared() + 2.0 * half_acceleration.dot(offset) - speed * speed
	var d := 2.0 * target_velocity.dot(offset)
	var e := offset.length_squared()
	var distance_error := func(t: float) -> float: return (((a * t + b) * t + c) * t + d) * t + e
	var slope := func(t: float) -> float: return ((4.0 * a * t + 3.0 * b) * t + 2.0 * c) * t + d

	# The derivative is monotonic between the roots of the second derivative.
	var slope_bounds: Array[float] = [0.0]
	if a > 0.0:
		var discriminant := 36.0 * b * b - 96.0 * a * c
		if discriminant >= 0.0:
			var root := sqrt(discriminant)
			for time: float in [(-6.0 * b - root) / (24.0 * a), (-6.0 * b + root) / (24.0 * a)]:
				if time > slope_bounds.back() and time < lifetime:
					slope_bounds.append(time)
	slope_bounds.append(lifetime)

	var distance_bounds: Array[float] = [0.0]
	for index in range(1, slope_bounds.size()):
		var start := slope_bounds[index - 1]
		var end := slope_bounds[index]
		var at_start: float = slope.call(start)
		var at_end: float = slope.call(end)
		if (at_start < 0.0) != (at_end < 0.0):
			distance_bounds.append(_bisect(slope, start, end, at_start))
	distance_bounds.append(lifetime)

	for index in range(1, distance_bounds.size()):
		var end := distance_bounds[index]
		var error: float = distance_error.call(end)
		if error <= 0.0 or is_zero_approx(error):
			var time := end
			if error < 0.0:
				var start := distance_bounds[index - 1]
				time = _bisect(distance_error, start, end, distance_error.call(start))
			if time > 0.0:
				return offset / time + target_velocity + half_acceleration * time
	return Vector3.ZERO


static func _bisect(evaluate: Callable, start: float, end: float, at_start: float) -> float:
	for iteration in 32:
		var middle := (start + end) * 0.5
		var value: float = evaluate.call(middle)
		if (value < 0.0) == (at_start < 0.0):
			start = middle
		else:
			end = middle
	return (start + end) * 0.5
