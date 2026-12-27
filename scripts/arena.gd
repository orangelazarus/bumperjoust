class_name Arena
extends Node3D
## The octagonal floor, padded walls, stands and lighting.

var map: ArenaMap
var game: JoustMatch         ## Only asked who has the hill.
var _hill_mat: StandardMaterial3D
var _crowd_mat: ShaderMaterial
var _excite := 0.0
var _props: Node3D
var _tokens: Array[Node3D] = []
var _time := 0.0


func _init(p_map: ArenaMap) -> void:
	map = p_map


func cheer(amount: float) -> void:
	_excite = minf(1.0, _excite + amount)


func _process(dt: float) -> void:
	_excite = move_toward(_excite, 0.0, dt * 0.35)
	_crowd_mat.set_shader_parameter("excite", 0.15 + _excite)
	_time += dt
	if _hill_mat and game:
		var up := game.on_hill()
		var want := Color(1.0, 0.8, 0.3)
		if up.size() == 1:
			want = up[0].color
		elif up.size() > 1:
			want = Color.WHITE if fmod(_time, 0.4) < 0.2 else Color(0.4, 0.4, 0.45)
		_hill_mat.albedo_color = Color(want, 0.3 + 0.08 * sin(_time * 4.0))
	for i in mini(_tokens.size(), map.pickups.size()):
		_tokens[i].visible = map.pickups[i].wait <= 0.0
		_tokens[i].rotation.y = _time * 2.0
		_tokens[i].position.y = map.ground(map.pickups[i].pos) + 1.0 + sin(_time * 3.0 + i) * 0.15


func _ready() -> void:
	_light()
	_floor()
	_walls()
	_decks()
	_hill()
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
	mat.set_shader_parameter("half_size", Vector2(map.half_x, map.half_z))
	mat.set_shader_parameter("corner", map.corner)
	var plane := PlaneMesh.new()
	plane.size = Vector2(map.half_x, map.half_z) * 2.0 + Vector2(100, 100)
	Car._mesh(self, plane, mat, Vector3.ZERO)


func _walls() -> void:
	var red := Car._mat(Color(0.75, 0.13, 0.15), 0.6)
	var cream := Car._mat(Color(0.93, 0.87, 0.74), 0.6)
	var rail := Car._mat(Color(0.95, 0.7, 0.25), 0.3, 0.6)
	var pts := map.corners(0.3)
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


func _decks() -> void:
	var side := Car._mat(Color(0.34, 0.2, 0.42), 0.8)
	var trim := Car._mat(Color(0.95, 0.7, 0.25), 0.3, 0.6)
	var tops: Array[StandardMaterial3D] = [Car._mat(Color(0.3, 0.27, 0.46), 0.5), Car._mat(Color(0.45, 0.36, 0.56), 0.5)]
	var slope := Car._mat(Color(0.52, 0.4, 0.3), 0.7)
	for s in map.solids:
		var a := s.rect.position
		var b := s.rect.end
		# Heights at the two x ends.
		var ha := s.height_at(Vector2(a.x, 0))
		var hb := s.height_at(Vector2(b.x, 0))
		var p: Array[Vector3] = [Vector3(a.x, ha, a.y), Vector3(b.x, hb, a.y), Vector3(b.x, hb, b.y), Vector3(a.x, ha, b.y)]
		var top := SurfaceTool.new()
		top.begin(Mesh.PRIMITIVE_TRIANGLES)
		_quad(top, p[0], p[1], p[2], p[3])
		Car._mesh(self, top.commit(), slope if s.uphill != 0.0 else tops[1 if s.high > 4.0 else 0], Vector3.ZERO)
		var sides := SurfaceTool.new()
		sides.begin(Mesh.PRIMITIVE_TRIANGLES)
		for i in 4:
			var u := p[i]
			var v := p[(i + 1) % 4]
			_quad(sides, v, u, Vector3(u.x, 0, u.z), Vector3(v.x, 0, v.z))
			if u.y + v.y > 0.1:
				var rail := BoxMesh.new()
				rail.size = Vector3(u.distance_to(v), 0.09, 0.14)
				var m := Car._mesh(self, rail, trim, (u + v) * 0.5)
				m.basis = Basis.looking_at((v - u).normalized()) * Basis(Vector3.UP, PI / 2)
		Car._mesh(self, sides.commit(), side, Vector3.ZERO)


## A sheet of light over the hill with a low glowing edge, in its king's colour.
func _hill() -> void:
	if not map.has_hill():
		return
	_hill_mat = StandardMaterial3D.new()
	_hill_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_hill_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_hill_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var size := map.hill.size
	var sheet := PlaneMesh.new()
	sheet.size = size
	Car._mesh(self, sheet, _hill_mat, Vector3(0, map.hill_y + 0.03, 0))
	for way: float in [-1.0, 1.0]:
		var long := BoxMesh.new()
		long.size = Vector3(size.x, 0.5, 0.08)
		Car._mesh(self, long, _hill_mat, Vector3(0, map.hill_y + 0.28, way * size.y * 0.5))
		var short := BoxMesh.new()
		short.size = Vector3(0.08, 0.5, size.y)
		Car._mesh(self, short, _hill_mat, Vector3(way * size.x * 0.5, map.hill_y + 0.28, 0))


## Corners clockwise seen from the front.
func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	st.set_normal((d - a).cross(b - a).normalized())
	for v: Vector3 in [a, b, c, a, c, d]:
		st.add_vertex(v)


func _stands() -> void:
	var wood := Car._mat(Color(0.17, 0.12, 0.2), 0.9)
	var seats: Array[Vector3] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for tier in 5:
		var pts := map.corners(7.0 + tier * 1.8)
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


## Rebuild the obstacles from the map. Called at the start of every round.
func show_obstacles() -> void:
	if _props:
		_props.queue_free()
	_props = Node3D.new()
	add_child(_props)
	var red := Car._mat(Color(0.75, 0.13, 0.15), 0.6)
	var cream := Car._mat(Color(0.93, 0.87, 0.74), 0.6)
	var gold := Car._mat(Color(0.95, 0.7, 0.25), 0.3, 0.6)
	var rubber := Car._mat(Color(0.07, 0.07, 0.08), 0.95)
	var tread := Car._mat(Color(0.85, 0.82, 0.75), 0.9)
	var teal := Car._mat(Color(0.05, 0.5, 0.55), 0.4)
	var lit := StandardMaterial3D.new()
	lit.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lit.albedo_color = Color(0.45, 1.0, 0.95)
	for o in map.obstacles:
		var at := Vector3(o.pos.x, 0, o.pos.y)
		match o.kind:
			ArenaMap.Kind.PILLAR:
				for k in 5:
					Car._mesh(_props, _drum(o.radius * 0.93, 0.5), red if k % 2 else cream, at + Vector3(0, 0.25 + k * 0.5, 0))
				Car._mesh(_props, _drum(o.radius, 0.3), gold, at + Vector3(0, 0.15, 0))
				Car._mesh(_props, _drum(o.radius, 0.2), gold, at + Vector3(0, 2.55, 0))
			ArenaMap.Kind.TYRES:
				for k in 2:
					var ring := TorusMesh.new()
					ring.outer_radius = o.radius
					ring.inner_radius = o.radius * 0.45
					Car._mesh(_props, ring, tread if k else rubber, at + Vector3(0, 0.28 + k * 0.5, 0))
			ArenaMap.Kind.BUMPER:
				Car._mesh(_props, _drum(o.radius * 0.8, 0.9), teal, at + Vector3(0, 0.45, 0))
				Car._mesh(_props, _drum(o.radius, 0.22), lit, at + Vector3(0, 0.45, 0))
				Car._mesh(_props, _drum(o.radius * 0.95, 0.15), cream, at + Vector3(0, 0.95, 0))


	_tokens.clear()
	var glow := StandardMaterial3D.new()
	glow.albedo_color = Color(0.12, 0.75, 0.2)
	glow.emission_enabled = true
	glow.emission = Color(0.1, 0.6, 0.15)
	glow.emission_energy_multiplier = 0.5
	var blue := glow.duplicate() as StandardMaterial3D
	blue.albedo_color = Color(0.15, 0.55, 1.0)
	blue.emission = Color(0.1, 0.4, 0.9)
	for k in map.pickups:
		var t := Node3D.new()
		_props.add_child(t)
		t.position = Vector3(k.pos.x, 1.0, k.pos.y)
		_tokens.append(t)
		if k.block:
			# A round shield, standing on edge.
			Car._mesh(t, _drum(0.75, 0.16), blue, Vector3.ZERO).rotation.x = PI / 2
			Car._mesh(t, _drum(0.28, 0.34), cream, Vector3.ZERO).rotation.x = PI / 2
			continue
		# An arrow pointing up.
		var head := CylinderMesh.new()
		head.top_radius = 0.0
		head.bottom_radius = 0.6
		head.height = 0.7
		head.radial_segments = 4
		Car._mesh(t, head, glow, Vector3(0, 0.4, 0))
		var stem := BoxMesh.new()
		stem.size = Vector3(0.36, 0.6, 0.36)
		Car._mesh(t, stem, glow, Vector3(0, -0.2, 0)).rotation.y = PI / 4


func _drum(radius: float, height: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = radius
	c.bottom_radius = radius
	c.height = height
	c.radial_segments = 32
	return c
