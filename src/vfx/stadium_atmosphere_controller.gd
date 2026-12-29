class_name StadiumAtmosphereController
extends Node3D
## Populates optimized MultiMeshInstance3D 3D grass tufts and reactive 3D stadium crowd, and drives 3.0s goal euphoria, camera flashes, and LED board sweeps.

const GRASS_SHADER_PATH: String = "res://assets/materials/grass_blades_3d.gdshader"
const CROWD_SHADER_PATH: String = "res://assets/materials/crowd_spectators_3d.gdshader"

var _crowd_material: ShaderMaterial = null
var _led_materials: Array[ShaderMaterial] = []
var _roof_led_materials: Array[StandardMaterial3D] = []

var _celebration_active: bool = false
var _celebration_elapsed: float = 0.0
var _celebration_duration: float = 3.0
var _celebration_intensity: float = 0.0

var _spectator_count: int = 0
var _grass_tuft_count: int = 0


func _ready() -> void:
	add_to_group("stadium_atmosphere")
	_collect_led_materials()
	_build_3d_grass_tufts()
	_build_3d_reactive_crowd()


func _collect_led_materials() -> void:
	var perim: Node = get_node_or_null("PerimeterBoards")
	if perim != null:
		for child: Node in perim.get_children():
			if child is MeshInstance3D:
				var mi: MeshInstance3D = child as MeshInstance3D
				if mi.material_override is ShaderMaterial:
					var sm: ShaderMaterial = mi.material_override as ShaderMaterial
					if not _led_materials.has(sm):
						_led_materials.append(sm)

	var roof_group: Node = get_node_or_null("StadiumRoof")
	if roof_group != null:
		_find_roof_led_materials(roof_group)


func _find_roof_led_materials(node: Node) -> void:
	if node is MeshInstance3D and node.name.contains("RoofLED"):
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi.material_override is StandardMaterial3D:
			var mat: StandardMaterial3D = mi.material_override as StandardMaterial3D
			if not _roof_led_materials.has(mat):
				_roof_led_materials.append(mat)
	for child: Node in node.get_children():
		_find_roof_led_materials(child)


func trigger_goal_celebration(duration_sec: float = 3.0) -> void:
	_celebration_active = true
	_celebration_elapsed = 0.0
	_celebration_duration = maxf(duration_sec, 1.0)


func _process(delta: float) -> void:
	if not _celebration_active:
		return

	_celebration_elapsed += delta
	if _celebration_elapsed >= _celebration_duration:
		_celebration_active = false
		_celebration_intensity = 0.0
	else:
		var attack: float = smoothstep(0.0, 0.14, _celebration_elapsed)
		var decay: float = 1.0 - smoothstep(_celebration_duration - 0.55, _celebration_duration, _celebration_elapsed)
		_celebration_intensity = clampf(attack * decay, 0.0, 1.0)

	if _crowd_material != null:
		_crowd_material.set_shader_parameter("celebration_intensity", _celebration_intensity)

	for sm: ShaderMaterial in _led_materials:
		if is_instance_valid(sm):
			sm.set_shader_parameter("goal_flash", _celebration_intensity)

	var pulse: float = 0.5 + 0.5 * sin(_celebration_elapsed * 14.0)
	var base_roof_col: Color = Color(0.24, 0.72, 1.0)
	var gold_col: Color = Color(1.0, 0.80, 0.18)
	var active_col: Color = base_roof_col.lerp(gold_col, _celebration_intensity * (0.45 + 0.55 * pulse))
	for rmat: StandardMaterial3D in _roof_led_materials:
		if is_instance_valid(rmat):
			rmat.emission = active_col
			rmat.emission_energy_multiplier = lerpf(1.55, 2.85, _celebration_intensity)


func _build_3d_grass_tufts() -> void:
	var grass_shader: Shader = load(GRASS_SHADER_PATH) as Shader
	if grass_shader == null:
		return

	var tuft_mesh: ArrayMesh = _create_grass_tuft_mesh()
	var grass_mat: ShaderMaterial = ShaderMaterial.new()
	grass_mat.shader = grass_shader

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20260501

	var transforms: Array[Transform3D] = []

	# 1. North & South penalty areas (camera-rich goal zones, skipping dirt wear & chalk lines)
	for side_z: float in PackedFloat32Array([-1.0, 1.0]):
		for _i: int in range(640):
			var gx: float = rng.randf_range(-17.5, 17.5)
			var gz: float = side_z * rng.randf_range(26.5, 41.6)
			if absf(gx) < 3.4 and absf(gz) > 38.8:
				continue
			if _is_near_chalk_line(gx, gz):
				continue
			transforms.append(_random_grass_transform(rng, gx, gz))

	# 2. Center circle & midfield spine
	for _i: int in range(520):
		var angle: float = rng.randf_range(0.0, TAU)
		var rad: float = sqrt(rng.randf()) * 14.5
		var gx: float = cos(angle) * rad
		var gz: float = sin(angle) * rad
		if rad < 0.7 or _is_near_chalk_line(gx, gz):
			continue
		transforms.append(_random_grass_transform(rng, gx, gz))

	# 3. Visible sideline touchline strips & corner arcs
	for side_x: float in PackedFloat32Array([-1.0, 1.0]):
		for _i: int in range(300):
			var gx: float = side_x * rng.randf_range(23.2, 26.5)
			var gz: float = rng.randf_range(-41.5, 41.5)
			if _is_near_chalk_line(gx, gz):
				continue
			transforms.append(_random_grass_transform(rng, gx, gz))

	_grass_tuft_count = transforms.size()
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = tuft_mesh
	mm.instance_count = _grass_tuft_count
	for idx: int in range(_grass_tuft_count):
		mm.set_instance_transform(idx, transforms[idx])

	var mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
	mmi.name = "GrassBlades3D"
	mmi.multimesh = mm
	mmi.material_override = grass_mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = 30.0
	add_child(mmi)


func _is_near_chalk_line(x: float, z: float) -> bool:
	var ax: float = absf(x)
	var az: float = absf(z)
	if az < 0.35 or absf(az - 42.0) < 0.45 or absf(ax - 27.0) < 0.45:
		return true
	var center_r: float = sqrt(x * x + z * z)
	if absf(center_r - 7.5) < 0.40:
		return true
	# Penalty box (x=+-16, z=+-28) & 6-yard box (x=+-7.5, z=+-37)
	if az > 27.5 and (absf(ax - 16.0) < 0.40 or absf(az - 28.0) < 0.40):
		return true
	if az > 36.5 and (absf(ax - 7.5) < 0.40 or absf(az - 37.0) < 0.40):
		return true
	return false


func _random_grass_transform(rng: RandomNumberGenerator, x: float, z: float) -> Transform3D:
	var yaw: float = rng.randf_range(0.0, TAU)
	var sc_xz: float = rng.randf_range(0.85, 1.15)
	# Strictly keeps final 3D grass blade height within 0.040m - 0.050m!
	var sc_y: float = rng.randf_range(0.90, 1.12)
	var b: Basis = Basis(Vector3.UP, yaw).scaled(Vector3(sc_xz, sc_y, sc_xz))
	return Transform3D(b, Vector3(x, 0.0, z))


func _create_grass_tuft_mesh() -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# 4 slender arched grass blades per tuft (base height 0.044m -> scaled 0.040m-0.050m, zero blocky triangles!)
	for b_idx: int in range(4):
		var ang: float = float(b_idx) * (PI * 0.25)
		var dir: Vector3 = Vector3(cos(ang), 0.0, sin(ang))
		var offset_r: Vector3 = Vector3(-sin(ang), 0.0, cos(ang)) * (0.012 * (1.0 if (b_idx % 2) == 0 else -1.0))
		var lean: Vector3 = Vector3(-sin(ang), 0.0, cos(ang)) * 0.011
		var half_w: float = 0.014
		var mid_w: float = 0.0085
		var mid_h: float = 0.023
		var tip_h: float = 0.044

		var p0: Vector3 = offset_r - dir * half_w
		var p1: Vector3 = offset_r + dir * half_w
		var p2: Vector3 = offset_r - dir * mid_w + Vector3(0.0, mid_h, 0.0) + lean * 0.45
		var p3: Vector3 = offset_r + dir * mid_w + Vector3(0.0, mid_h, 0.0) + lean * 0.45
		var tip: Vector3 = offset_r + Vector3(0.0, tip_h, 0.0) + lean

		# Lower quad (UV.y = 1.0 at root -> 0.45 at mid)
		st.set_uv(Vector2(0.0, 1.0)); st.add_vertex(p0)
		st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(p1)
		st.set_uv(Vector2(1.0, 0.45)); st.add_vertex(p3)

		st.set_uv(Vector2(0.0, 1.0)); st.add_vertex(p0)
		st.set_uv(Vector2(1.0, 0.45)); st.add_vertex(p3)
		st.set_uv(Vector2(0.0, 0.45)); st.add_vertex(p2)

		# Upper tapered tip triangle (UV.y = 0.0 at tip)
		st.set_uv(Vector2(0.0, 0.45)); st.add_vertex(p2)
		st.set_uv(Vector2(1.0, 0.45)); st.add_vertex(p3)
		st.set_uv(Vector2(0.5, 0.0)); st.add_vertex(tip)

	st.generate_normals()
	return st.commit()


func _build_3d_reactive_crowd() -> void:
	var crowd_shader: Shader = load(CROWD_SHADER_PATH) as Shader
	if crowd_shader == null:
		return

	var spec_mesh: ArrayMesh = _create_spectator_mesh()
	_crowd_material = ShaderMaterial.new()
	_crowd_material.shader = crowd_shader
	_crowd_material.set_shader_parameter("celebration_intensity", 0.0)

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20260505

	var transforms: Array[Transform3D] = []
	var colors: Array[Color] = []
	var customs: Array[Color] = []

	# Populate Lower & Upper tiers of all 4 main stands (North, South, West, East)
	# North Stand (behind NorthGoal z = -42, facing +Z toward pitch)
	_populate_stand_tier(rng, transforms, colors, customs, Vector3(0.0, 1.70, -49.5), Vector3(1.0, 0.0, 0.0), Vector3(0.0, 0.56, -0.96), 0.0, 62.0, 8, 1.15, 0.0, false)
	_populate_stand_tier(rng, transforms, colors, customs, Vector3(0.0, 7.60, -58.2), Vector3(1.0, 0.0, 0.0), Vector3(0.0, 0.68, -0.94), 0.0, 62.0, 7, 1.35, 0.0, false)

	# South Stand (behind SouthGoal z = +42, facing -Z toward pitch — away fans mix!)
	_populate_stand_tier(rng, transforms, colors, customs, Vector3(0.0, 1.70, 49.5), Vector3(-1.0, 0.0, 0.0), Vector3(0.0, 0.56, 0.96), PI, 62.0, 7, 1.25, 0.0, true)
	_populate_stand_tier(rng, transforms, colors, customs, Vector3(0.0, 7.60, 58.2), Vector3(-1.0, 0.0, 0.0), Vector3(0.0, 0.68, 0.94), PI, 62.0, 6, 1.45, 0.0, true)

	# West Stand (along x = -34.5, facing +X toward pitch)
	_populate_stand_tier(rng, transforms, colors, customs, Vector3(-34.8, 1.85, 0.0), Vector3(0.0, 0.0, -1.0), Vector3(-0.96, 0.56, 0.0), PI * 0.5, 92.0, 8, 1.35, 0.0, false)
	_populate_stand_tier(rng, transforms, colors, customs, Vector3(-43.6, 7.80, 0.0), Vector3(0.0, 0.0, -1.0), Vector3(-0.94, 0.68, 0.0), PI * 0.5, 92.0, 7, 1.55, 0.0, false)

	# East Stand (along x = +34.5, facing -X toward pitch)
	_populate_stand_tier(rng, transforms, colors, customs, Vector3(34.8, 1.85, 0.0), Vector3(0.0, 0.0, 1.0), Vector3(0.96, 0.56, 0.0), -PI * 0.5, 92.0, 8, 1.35, 0.0, false)
	_populate_stand_tier(rng, transforms, colors, customs, Vector3(43.6, 7.80, 0.0), Vector3(0.0, 0.0, 1.0), Vector3(0.94, 0.68, 0.0), -PI * 0.5, 92.0, 7, 1.55, 0.0, false)

	_spectator_count = transforms.size()
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = spec_mesh
	mm.instance_count = _spectator_count
	for idx: int in range(_spectator_count):
		mm.set_instance_transform(idx, transforms[idx])
		mm.set_instance_color(idx, colors[idx])
		mm.set_instance_custom_data(idx, customs[idx])

	var mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
	mmi.name = "ReactiveCrowd3D"
	mmi.multimesh = mm
	mmi.material_override = _crowd_material
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)


func _populate_stand_tier(
	rng: RandomNumberGenerator,
	transforms: Array[Transform3D],
	colors: Array[Color],
	customs: Array[Color],
	origin: Vector3,
	along_dir: Vector3,
	row_step_vec: Vector3,
	facing_yaw: float,
	span_length: float,
	rows: int,
	seat_spacing: float,
	_unused: float,
	away_section: bool
) -> void:
	var seats_per_row: int = int(span_length / seat_spacing)
	var half_span: float = span_length * 0.5
	for r: int in range(rows):
		for c: int in range(seats_per_row):
			var u: float = (float(c) + 0.5) / float(seats_per_row)
			# Leave clean architectural stair aisles and tunnel vomitory openings clear
			var aisle_mod: float = fmod(u * 6.0, 1.0)
			if aisle_mod < 0.075 or aisle_mod > 0.925:
				continue
			if r <= 2 and (absf(u - 0.25) < 0.045 or absf(u - 0.75) < 0.045):
				continue
			# Natural ~82% attendance occupancy so stadium seats peek realistically between fans
			if rng.randf() > 0.82:
				continue

			var offset_along: float = -half_span + u * span_length + rng.randf_range(-0.18, 0.18)
			var pos: Vector3 = origin + along_dir * offset_along + row_step_vec * float(r)
			var yaw_jit: float = facing_yaw + rng.randf_range(-0.24, 0.24)
			var sc: float = rng.randf_range(0.88, 1.14)
			var b: Basis = Basis(Vector3.UP, yaw_jit).scaled(Vector3(sc, sc, sc))
			transforms.append(Transform3D(b, pos))
			colors.append(_pick_fan_jersey_color(rng, away_section))
			customs.append(Color(rng.randf(), rng.randf(), rng.randf(), rng.randf()))


func _pick_fan_jersey_color(rng: RandomNumberGenerator, away_section: bool) -> Color:
	var roll: float = rng.randf()
	var col: Color
	if away_section:
		if roll < 0.42:
			col = Color(0.82, 0.14, 0.18) # away red jersey
		elif roll < 0.64:
			col = Color(0.90, 0.92, 0.96) # crisp white
		elif roll < 0.82:
			col = Color(0.16, 0.18, 0.24) # charcoal jacket
		elif roll < 0.92:
			col = Color(0.12, 0.36, 0.84) # neutral blue fan
		else:
			col = Color(0.94, 0.74, 0.16) # gold scarf/shirt
	else:
		if roll < 0.38:
			col = Color(0.10, 0.34, 0.86) # home royal blue
		elif roll < 0.60:
			col = Color(0.88, 0.91, 0.96) # crisp white jersey
		elif roll < 0.76:
			col = Color(0.14, 0.17, 0.24) # dark navy/charcoal coat
		elif roll < 0.88:
			col = Color(0.96, 0.76, 0.14) # club gold jersey/scarf
		elif roll < 0.95:
			col = Color(0.20, 0.56, 0.88) # sky blue
		else:
			col = Color(0.76, 0.16, 0.20) # scattered away red
	var v: float = rng.randf_range(0.84, 1.14)
	return Color(clampf(col.r * v, 0.0, 1.0), clampf(col.g * v, 0.0, 1.0), clampf(col.b * v, 0.0, 1.0), 1.0)


func _create_spectator_mesh() -> ArrayMesh:
	# Stylized Roblox/FC-proportioned seated/standing spectator: torso + head + 2 raised/side arms
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Torso (UV.x = 0.0 -> shirt color)
	_append_box(st, Vector3(0.0, 0.44, 0.0), Vector3(0.46, 0.52, 0.26), 0.0)
	# Head (UV.x = 0.5 -> skin color)
	_append_box(st, Vector3(0.0, 0.88, 0.0), Vector3(0.26, 0.27, 0.26), 0.5)
	# Left & Right arms (UV.x = 0.95 -> animated upward during goal euphoria + camera flash carrier)
	_append_box(st, Vector3(-0.31, 0.52, 0.04), Vector3(0.14, 0.42, 0.15), 0.95)
	_append_box(st, Vector3(0.31, 0.52, 0.04), Vector3(0.14, 0.42, 0.15), 0.95)

	st.generate_normals()
	return st.commit()


func _append_box(st: SurfaceTool, center: Vector3, size: Vector3, part_u: float) -> void:
	var hx: float = size.x * 0.5
	var hy: float = size.y * 0.5
	var hz: float = size.z * 0.5
	var v000: Vector3 = center + Vector3(-hx, -hy, -hz)
	var v100: Vector3 = center + Vector3(hx, -hy, -hz)
	var v110: Vector3 = center + Vector3(hx, hy, -hz)
	var v010: Vector3 = center + Vector3(-hx, hy, -hz)
	var v001: Vector3 = center + Vector3(-hx, -hy, hz)
	var v101: Vector3 = center + Vector3(hx, -hy, hz)
	var v111: Vector3 = center + Vector3(hx, hy, hz)
	var v011: Vector3 = center + Vector3(-hx, hy, hz)

	# Outward CCW winding (Godot front faces)
	_add_quad(st, v001, v101, v111, v011, part_u) # +Z
	_add_quad(st, v100, v000, v010, v110, part_u) # -Z
	_add_quad(st, v101, v100, v110, v111, part_u) # +X
	_add_quad(st, v000, v001, v011, v010, part_u) # -X
	_add_quad(st, v011, v111, v110, v010, part_u) # +Y
	_add_quad(st, v000, v100, v101, v001, part_u) # -Y


func _add_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, part_u: float) -> void:
	var ya: float = clampf(a.y, 0.0, 1.0)
	var yb: float = clampf(b.y, 0.0, 1.0)
	var yc: float = clampf(c.y, 0.0, 1.0)
	var yd: float = clampf(d.y, 0.0, 1.0)
	st.set_uv(Vector2(part_u, ya)); st.add_vertex(a)
	st.set_uv(Vector2(part_u, yb)); st.add_vertex(b)
	st.set_uv(Vector2(part_u, yc)); st.add_vertex(c)
	st.set_uv(Vector2(part_u, ya)); st.add_vertex(a)
	st.set_uv(Vector2(part_u, yc)); st.add_vertex(c)
	st.set_uv(Vector2(part_u, yd)); st.add_vertex(d)


func get_crowd_celebration_intensity() -> float:
	return _celebration_intensity


func get_spectator_count() -> int:
	return _spectator_count


func get_grass_tuft_count() -> int:
	return _grass_tuft_count
