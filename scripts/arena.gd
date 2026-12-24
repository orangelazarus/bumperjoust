class_name Arena
extends Node3D
## The octagonal floor, padded walls, stands and lighting.

const HALF_X := 30.0
const HALF_Z := 21.0
const CORNER := 9.0          ## Length cut off each corner.
const S := 0.70710678
const NORMALS: Array[Vector2] = [
	Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1),
	Vector2(S, S), Vector2(S, -S), Vector2(-S, S), Vector2(-S, -S),
]

var _crowd_mat: ShaderMaterial
var _excite := 0.0


## Distance from the centre to the wall whose outward normal is n.
static func wall_distance(n: Vector2) -> float:
	if n.y == 0.0:
		return HALF_X
	if n.x == 0.0:
		return HALF_Z
	return (HALF_X + HALF_Z - CORNER) * S


static func clamp_inside(p: Vector2, margin: float) -> Vector2:
	for n in NORMALS:
		var over := p.dot(n) - (wall_distance(n) - margin)
		if over > 0.0:
			p -= n * over
	return p


## Corners of the octagon grown outwards by `grow`.
static func corners(grow := 0.0) -> PackedVector2Array:
	var x := HALF_X + grow
	var z := HALF_Z + grow
	var c := CORNER + grow * (2.0 - sqrt(2.0))
	return PackedVector2Array([
		Vector2(x, -z + c), Vector2(x, z - c), Vector2(x - c, z), Vector2(-x + c, z),
		Vector2(-x, z - c), Vector2(-x, -z + c), Vector2(-x + c, -z), Vector2(x - c, -z),
	])


func cheer(amount: float) -> void:
	_excite = minf(1.0, _excite + amount)


func _process(dt: float) -> void:
	_excite = move_toward(_excite, 0.0, dt * 0.35)
	_crowd_mat.set_shader_parameter("excite", 0.15 + _excite)


func _ready() -> void:
	_light()
	_floor()
	_walls()
	_stands()


func _light() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.045, 0.035, 0.09)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.58, 0.8)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.glow_intensity = 0.5
	env.glow_hdr_threshold = 1.0
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-62, 35, 0)
	sun.light_color = Color(1.0, 0.94, 0.84)
	sun.light_energy = 1.15
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 70.0
	add_child(sun)


func _floor() -> void:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
uniform vec2 half_size;
uniform float corner;
varying vec2 w;
void vertex() { w = VERTEX.xz; }
float line(float d, float width) { float a = fwidth(d); return 1.0 - smoothstep(width - a, width + a, abs(d)); }
void fragment() {
	vec2 q = abs(w);
	float edge = max(max(q.x - half_size.x, q.y - half_size.y), (q.x + q.y - half_size.x - half_size.y + corner) * 0.7071);
	vec2 cell = floor(w / 3.0);
	float check = mod(cell.x + cell.y, 2.0);
	vec3 c = mix(vec3(0.115, 0.10, 0.19), vec3(0.165, 0.145, 0.26), check);
	float r = length(w);
	float marks = max(line(r - 6.0, 0.12), line(w.x, 0.08) * step(6.0, r));
	marks = max(marks, line(edge + 1.6, 0.14));
	c = mix(c, vec3(0.95, 0.72, 0.25), marks * 0.8);
	c *= 1.0 - 0.45 * smoothstep(-3.0, 0.0, edge);
	c = mix(c, vec3(0.03, 0.025, 0.05), step(0.0, edge));
	ALBEDO = c;
	ROUGHNESS = 0.45;
	SPECULAR = 0.4;
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("half_size", Vector2(HALF_X, HALF_Z))
	mat.set_shader_parameter("corner", CORNER)
	var plane := PlaneMesh.new()
	plane.size = Vector2(160, 140)
	Car._mesh(self, plane, mat, Vector3.ZERO)


func _walls() -> void:
	var red := Car._mat(Color(0.75, 0.13, 0.15), 0.6)
	var cream := Car._mat(Color(0.93, 0.87, 0.74), 0.6)
	var rail := Car._mat(Color(0.95, 0.7, 0.25), 0.3, 0.6)
	var pts := corners(0.3)
	var bulbs: Array[Vector3] = []
	var k := 0
	for i in pts.size():
		var a := pts[i]
		var b := pts[(i + 1) % pts.size()]
		var n := roundi(a.distance_to(b) / 2.6)
		var along := (b - a) / n
		var yaw := -along.angle()
		for j in n:
			var mid := a + along * (j + 0.5)
			var box := BoxMesh.new()
			box.size = Vector3(along.length() + 0.05, 0.95, 0.6)
			Car._mesh(self, box, red if k % 2 else cream, Vector3(mid.x, 0.475, mid.y)).rotation.y = yaw
			k += 1
			bulbs.append(Vector3(mid.x, 1.16, mid.y))
		var top := BoxMesh.new()
		top.size = Vector3(a.distance_to(b) + 0.25, 0.12, 0.7)
		var m := (a + b) * 0.5
		Car._mesh(self, top, rail, Vector3(m.x, 1.0, m.y)).rotation.y = yaw
	var s := SphereMesh.new()
	s.radius = 0.13
	s.height = 0.26
	s.radial_segments = 10
	s.rings = 5
	var bm := StandardMaterial3D.new()
	bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bm.albedo_color = Color(1.0, 0.87, 0.55)
	s.material = bm
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = s
	mm.instance_count = bulbs.size()
	for i in bulbs.size():
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, bulbs[i]))
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	add_child(mi)


func _stands() -> void:
	var wood := Car._mat(Color(0.17, 0.12, 0.2), 0.9)
	var seats: Array[Vector3] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for tier in 5:
		var pts := corners(7.0 + tier * 1.8)
		var h := 0.6 + tier * 0.9
		for i in pts.size():
			var a := pts[i]
			var b := pts[(i + 1) % pts.size()]
			var m := (a + b) * 0.5
			var box := BoxMesh.new()
			box.size = Vector3(a.distance_to(b) + 0.8, h, 1.8)
			Car._mesh(self, box, wood, Vector3(m.x, h * 0.5, m.y)).rotation.y = -(b - a).angle()
			var count := int(a.distance_to(b) / 1.05)
			for j in count:
				if rng.randf() < 0.82:
					var p := a.lerp(b, (j + 0.5 + rng.randf_range(-0.2, 0.2)) / count)
					seats.append(Vector3(p.x, h + 0.45, p.y))
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
uniform float excite = 0.2;
varying vec3 tint;
void vertex() {
	float seed = INSTANCE_CUSTOM.x * 40.0;
	VERTEX.y += abs(sin(TIME * (3.0 + INSTANCE_CUSTOM.y * 4.0) + seed)) * excite * 0.7;
	tint = COLOR.rgb;
}
void fragment() { ALBEDO = tint; ROUGHNESS = 0.9; }
"""
	_crowd_mat = ShaderMaterial.new()
	_crowd_mat.shader = sh
	var body := CapsuleMesh.new()
	body.radius = 0.3
	body.height = 1.1
	body.radial_segments = 8
	body.rings = 3
	body.material = _crowd_mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = body
	mm.instance_count = seats.size()
	for i in seats.size():
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, seats[i]))
		mm.set_instance_color(i, Color.from_hsv(rng.randf(), 0.55, rng.randf_range(0.25, 0.6)))
		mm.set_instance_custom_data(i, Color(rng.randf(), rng.randf(), 0, 0))
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
