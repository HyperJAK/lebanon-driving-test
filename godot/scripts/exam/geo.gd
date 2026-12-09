class_name Geo
## 2D (x, z) geometry helpers for exam rules. Lines: {x, z, h (radians, heading of traffic), hw (half width)}.

static func seg_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab = b - a
	var t = clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-9), 0.0, 1.0)
	return p.distance_to(a + ab * t)

static func seg_cross(p1: Vector2, p2: Vector2, a: Vector2, b: Vector2) -> bool:
	return Geometry2D.segment_intersects_segment(p1, p2, a, b) != null

## Position of point p relative to a line: along = distance past the line in its heading direction, lat = sideways
static func line_rel(p: Vector3, line: Dictionary) -> Vector2:
	var f = Vector2(sin(line.h), cos(line.h))
	var d = Vector2(p.x - line.x, p.z - line.z)
	return Vector2(d.dot(f), d.x * f.y - d.y * f.x)   # (along, lat)

static func in_poly(p: Vector3, poly: Array) -> bool:
	var pts = PackedVector2Array()
	for q in poly: pts.append(Vector2(q[0], q[1]))
	return Geometry2D.is_point_in_polygon(Vector2(p.x, p.z), pts)

static func car_in(car: Vehicle, poly: Array) -> bool:
	for c in car.corners():
		if not in_poly(c, poly): return false
	return true

## cos of the angle between the car's heading and heading h
static func aligned(car: Vehicle, h: float) -> float:
	return cos(car.heading() - h)

## distance from point p to the car's footprint (0 if inside)
static func dist_to_car(car: Vehicle, p: Vector3) -> float:
	var local = car.global_transform.affine_inverse() * p
	var q = Vector2(maxf(absf(local.x) - car.spec.W / 2.0, 0.0), maxf(absf(local.z) - car.spec.L / 2.0, 0.0))
	return q.length()

static func arc(cx: float, cz: float, r: float, a0: float, a1: float, n := 12) -> Array:
	var out = []
	for i in n + 1:
		var a = deg_to_rad(a0 + (a1 - a0) * i / float(n))
		out.append([cx + r * cos(a), cz + r * sin(a)])
	return out
