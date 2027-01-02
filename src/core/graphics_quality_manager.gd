class_name GraphicsQualityManager
extends Node
## Adaptive Mobile/Web/Desktop Graphics Preset Manager (AUTO / MOBILE / HIGH):
## - Auto-selects MOBILE on Web (HTML5) or mobile OS features to sustain smooth FPS on mid-range Android devices
##   without sacrificing player or pitch grass crispness.
## - Scales directional shadow atlas & splits, 3D grass MultiMeshInstance3D density, spectator count, and rain particles.

signal quality_changed(preset_mode: String, effective_preset: String)

var _stadium_node: Node = null
var _weather_mgr: WeatherManager = null
var _preset_mode: String = "AUTO" # AUTO | MOBILE | HIGH
var _effective_preset: String = "HIGH"


func _ready() -> void:
	add_to_group("graphics_quality_manager")


func set_references(stadium_node: Node, weather_mgr: WeatherManager) -> void:
	_stadium_node = stadium_node
	_weather_mgr = weather_mgr
	apply_preset(_preset_mode)


func set_quality_preset(mode_name: String) -> String:
	var norm: String = mode_name.to_upper()
	if norm != "AUTO" and norm != "MOBILE" and norm != "HIGH":
		norm = "AUTO"
	_preset_mode = norm
	return apply_preset(_preset_mode)


func apply_preset(mode_name: String = "AUTO") -> String:
	_preset_mode = mode_name.to_upper()
	if _preset_mode == "MOBILE":
		_effective_preset = "MOBILE"
	elif _preset_mode == "HIGH":
		_effective_preset = "HIGH"
	else:
		var is_web_or_mobile: bool = (
			OS.has_feature("web")
			or OS.has_feature("mobile")
			or OS.has_feature("android")
			or OS.has_feature("ios")
		)
		_effective_preset = "MOBILE" if is_web_or_mobile else "HIGH"

	var is_mobile: bool = (_effective_preset == "MOBILE")

	# 1. Directional shadow atlas resolution (1024 on mobile/web vs 2048 on desktop)
	RenderingServer.directional_shadow_atlas_set_size(1024 if is_mobile else 2048, true)

	# 2. Tune Stadium DirectionalLight3D shadow distance & splits + 3D grass MultiMesh density
	if _stadium_node != null and is_instance_valid(_stadium_node):
		_apply_stadium_node_quality(_stadium_node, is_mobile)

	# 3. Cap rain particle density on mobile/web while preserving wet specular look
	if _weather_mgr != null:
		_weather_mgr.set_rain_density_scale(0.38 if is_mobile else 1.0)
		# Phase 5: halve big additive floodlight mist quads on MOBILE to cut fill-rate overdraw
		_weather_mgr.set_quality_scale(is_mobile)

	# 4. Sprint 12: scale kick impact particles & ball trail ribbon for sustained 60 FPS on Android
	var vfx_scale: float = 0.60 if is_mobile else 1.0
	for node: Node in get_tree().get_nodes_in_group("kick_impact_vfx"):
		if node.has_method("set_quality_scale"):
			node.call("set_quality_scale", vfx_scale)
	for node: Node in get_tree().get_nodes_in_group("ball_trail"):
		if node.has_method("set_quality_scale"):
			node.call("set_quality_scale", vfx_scale)

	quality_changed.emit(_preset_mode, _effective_preset)
	return _effective_preset


func _apply_stadium_node_quality(node: Node, is_mobile: bool) -> void:
	if node is DirectionalLight3D:
		var dl: DirectionalLight3D = node as DirectionalLight3D
		dl.directional_shadow_max_distance = 58.0 if is_mobile else 110.0
		dl.directional_shadow_mode = (
			DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if is_mobile else DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
		)
	elif node is MultiMeshInstance3D:
		var mmi: MultiMeshInstance3D = node as MultiMeshInstance3D
		if mmi.multimesh != null:
			var total_inst: int = mmi.multimesh.instance_count
			if mmi.name == "GrassBlades3D":
				mmi.multimesh.visible_instance_count = int(round(float(total_inst) * 0.35)) if is_mobile else -1
				mmi.visibility_range_end = 18.0 if is_mobile else 30.0
			elif mmi.name.contains("Crowd") or mmi.name.contains("Spectator"):
				mmi.multimesh.visible_instance_count = int(round(float(total_inst) * 0.72)) if is_mobile else -1
	for child: Node in node.get_children():
		_apply_stadium_node_quality(child, is_mobile)


func get_preset_mode() -> String:
	return _preset_mode


func get_effective_preset() -> String:
	return _effective_preset
