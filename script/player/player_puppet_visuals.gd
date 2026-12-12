extends Node3D
class_name PlayerPuppetVisuals
## Hand-crafted, stylized cozy woodland survivor representation for remote multiplayer peers.
## Designed for 60 FPS on low-end mobile (Mali-G57 / PowerVR):
## - Charming, warm low-poly proportions (Parka coat, knit beanie with pom-pom, backpack with bedroll, mittens & boots).
## - Expressive articulated limb hierarchy (independent swinging legs/arms, breathing torso, head pitch & glance).
## - Living emotional reactions: campfire warming pose, night shivering, landing impact squash, dynamic turn lean.
## - 100% compliant with Vindigo's master color palette (models_color-pallete-real.png) and draw call budgets.

const STICK_HAND_MESH := preload("res://models/game_ready/stick_onhand.tres")
const PUPPET_SHADER := preload("res://shaders/vindigo_max.gdshader")
const DROP_SHADOW_SHADER := preload("res://shaders/drop_shadow_ao.gdshader")

const SLOT_COLORS: Array[Color] = [
	Color(0.86, 0.65, 0.28, 1.0), # 0: Ochre Honey
	Color(0.38, 0.68, 0.45, 1.0), # 1: Pine Sage
	Color(0.78, 0.34, 0.29, 1.0), # 2: Rust Ember
	Color(0.36, 0.58, 0.80, 1.0), # 3: Dusk Azure
	Color(0.66, 0.44, 0.72, 1.0), # 4: Heath Plum
	Color(0.78, 0.72, 0.58, 1.0), # 5: Birch Sand
]

# --- Hierarchy Nodes ---
var _torso_pivot: Node3D = null
var _torso_mesh: MeshInstance3D = null
var _head_pivot: Node3D = null
var _head_mesh: MeshInstance3D = null
var _left_arm_pivot: Node3D = null
var _left_arm_mesh: MeshInstance3D = null
var _right_arm_pivot: Node3D = null
var _right_arm_mesh: MeshInstance3D = null
var _left_leg_pivot: Node3D = null
var _left_leg_mesh: MeshInstance3D = null
var _right_leg_pivot: Node3D = null
var _right_leg_mesh: MeshInstance3D = null
var _scarf_pivot: Node3D = null
var _scarf_mesh: MeshInstance3D = null

var _beam_mesh: MultiMeshInstance3D = null
var _beam_mat: ShaderMaterial = null
var _sticks_mmi: MultiMeshInstance3D = null
var _name_label: Label3D = null
var _held_tool_mesh: MeshInstance3D = null
var _tool_anchor: Node3D = null
var _drop_shadow: MultiMeshInstance3D = null
var _drop_shadow_mat: ShaderMaterial = null
var _unified_mats: Array[ShaderMaterial] = []
var _time_mgr: Node = null
var _campfire_ref: Node3D = null

# --- State & Animation Parameters ---
var _slot_color: Color = Color(0.86, 0.65, 0.28, 1.0)
var _display_name: String = "Survivor"
var _last_sticks: int = -1
var _walk_phase: float = 0.0
var _idle_time: float = 0.0
var _crouch_blend: float = 0.0
var _land_squash: float = 0.0
var _warmth_blend: float = 0.0
var _shiver_blend: float = 0.0
var _last_ground_y: float = 0.0
var _cam_cached: Camera3D = null
var _fade_accum: float = 0.0
var _shadow_accum: float = 1.0
var _last_shadow_pos: Vector3 = Vector3(9999.0, 9999.0, 9999.0)
var _last_yaw: float = 0.0
var _yaw_velocity: float = 0.0


func build(p_slot_color: Color, p_name: String) -> void:
	_slot_color = p_slot_color
	_display_name = p_name
	_clear_children()
	position.y = -0.48

	var body_mat := ShaderMaterial.new()
	body_mat.shader = PUPPET_SHADER
	body_mat.set_shader_parameter("saturation_day", 1.08)
	body_mat.set_shader_parameter("saturation_night", 0.65)
	body_mat.set_shader_parameter("sky_fill", 0.55)
	body_mat.set_shader_parameter("shade_floor", 0.22)
	body_mat.set_shader_parameter("contact_ao_mode", 1)
	body_mat.set_shader_parameter("contact_ao_strength", 0.32)
	body_mat.set_shader_parameter("enable_wet_film", true)
	body_mat.set_shader_parameter("wet_top_darken", 0.36)
	body_mat.set_shader_parameter("wet_side_darken", 0.14)
	_unified_mats.append(body_mat)

	var slot_idx := _slot_index_for_color(_slot_color)
	var slot_row := 2 if slot_idx < 3 else 3
	var slot_col0 := (slot_idx % 3) * 5
	var uv_collar := _swatch_uv(slot_col0 + 0, slot_row)
	var uv_coat := _swatch_uv(slot_col0 + 1, slot_row)
	var uv_sleeve := _swatch_uv(slot_col0 + 2, slot_row)
	var uv_hat := _swatch_uv(slot_col0 + 3, slot_row)
	var uv_pom := _swatch_uv(slot_col0 + 4, slot_row)

	var uv_boots := _swatch_uv(0, 1) # Deep leather brown
	var uv_pants := _swatch_uv(1, 1) # Charcoal wool
	var uv_pack := _swatch_uv(2, 1)  # Rugged canvas
	var uv_bedroll := Vector2(108.0 / 256.0, 16.0 / 128.0) # Warm fleece tan
	var uv_skin := _swatch_uv(4, 1)  # Warm skin tone
	var uv_torch := _swatch_uv(5, 1) # Flashlight metal
	var uv_lens := _swatch_uv(6, 1)  # Flashlight lens ivory
	var uv_eye := Vector2(60.0 / 256.0, 100.0 / 128.0) # Obsidian eye bead
	var uv_glint := _swatch_uv(6, 1) # Eye reflection glint

	# -------------------------------------------------------------------------
	# 1. Torso Pivot & Cozy Parka Mesh (Parka Body + Cowl + Backpack + Bedroll)
	# -------------------------------------------------------------------------
	_torso_pivot = Node3D.new()
	_torso_pivot.name = "TorsoPivot"
	_torso_pivot.position = Vector3(0.0, 0.44, 0.0)
	add_child(_torso_pivot)

	var st_torso := SurfaceTool.new()
	st_torso.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Warm Quilted Parka Body (subtly flared at hips for a cozy silhouette)
	_add_tapered_box(st_torso, Transform3D(Basis(), Vector3(0.0, -0.04, 0.0)), Vector3(0.44, 0.46, 0.28), Vector3(0.48, 0.46, 0.30), uv_coat)
	# Puffy Scarf Cowl around neck
	_add_tapered_box(st_torso, Transform3D(Basis(), Vector3(0.0, 0.20, 0.0)), Vector3(0.38, 0.12, 0.32), Vector3(0.42, 0.12, 0.34), uv_collar)
	# Wooden Toggles down front center
	_add_box(st_torso, Transform3D(Basis(), Vector3(0.0, 0.06, -0.155)), Vector3(0.05, 0.02, 0.02), uv_bedroll)
	_add_box(st_torso, Transform3D(Basis(), Vector3(0.0, -0.06, -0.155)), Vector3(0.05, 0.02, 0.02), uv_bedroll)
	_add_box(st_torso, Transform3D(Basis(), Vector3(0.0, -0.18, -0.155)), Vector3(0.05, 0.02, 0.02), uv_bedroll)
	# Adventurer Canvas Backpack
	_add_box(st_torso, Transform3D(Basis(), Vector3(0.0, -0.02, 0.20)), Vector3(0.32, 0.38, 0.15), uv_pack)
	# Rolled Sleeping Bag / Blanket on top of backpack
	_add_cylinder(st_torso, Transform3D(Basis(Vector3.FORWARD, PI * 0.5), Vector3(0.0, 0.18, 0.20)), 0.065, 0.36, 6, uv_bedroll)
	# Leather Straps holding bedroll
	_add_box(st_torso, Transform3D(Basis(), Vector3(-0.11, 0.18, 0.20)), Vector3(0.03, 0.14, 0.14), uv_boots)
	_add_box(st_torso, Transform3D(Basis(), Vector3(0.11, 0.18, 0.20)), Vector3(0.03, 0.14, 0.14), uv_boots)
	st_torso.index()

	_torso_mesh = MeshInstance3D.new()
	_torso_mesh.name = "TorsoMesh"
	_torso_mesh.mesh = st_torso.commit()
	_torso_mesh.material_override = body_mat
	_torso_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_torso_mesh.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_torso_pivot.add_child(_torso_mesh)

	# Scarf Tails Pivot (sways with wind and motion)
	_scarf_pivot = Node3D.new()
	_scarf_pivot.name = "ScarfPivot"
	_scarf_pivot.position = Vector3(0.08, 0.16, -0.15)
	_torso_pivot.add_child(_scarf_pivot)

	var st_scarf := SurfaceTool.new()
	st_scarf.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_box(st_scarf, Transform3D(Basis(Vector3.FORWARD, 0.15), Vector3(0.0, -0.12, 0.0)), Vector3(0.07, 0.24, 0.025), uv_collar)
	_add_box(st_scarf, Transform3D(Basis(Vector3.FORWARD, -0.10), Vector3(0.06, -0.16, 0.005)), Vector3(0.06, 0.28, 0.025), uv_collar)
	st_scarf.index()
	_scarf_mesh = MeshInstance3D.new()
	_scarf_mesh.name = "ScarfMesh"
	_scarf_mesh.mesh = st_scarf.commit()
	_scarf_mesh.material_override = body_mat
	_scarf_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_scarf_mesh.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_scarf_pivot.add_child(_scarf_mesh)

	# -------------------------------------------------------------------------
	# 2. Head Pivot & Cozy Face / Slouchy Beanie Mesh
	# -------------------------------------------------------------------------
	_head_pivot = Node3D.new()
	_head_pivot.name = "HeadPivot"
	_head_pivot.position = Vector3(0.0, 0.32, 0.0) # Relative to torso pivot
	_torso_pivot.add_child(_head_pivot)

	var st_head := SurfaceTool.new()
	st_head.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Warm face base
	_add_box(st_head, Transform3D(Basis(), Vector3(0.0, 0.08, 0.0)), Vector3(0.28, 0.24, 0.26), uv_skin)
	# Expressive Faceted Eye Beads with white reflection glint
	_add_box(st_head, Transform3D(Basis(), Vector3(-0.075, 0.07, -0.135)), Vector3(0.038, 0.038, 0.02), uv_eye)
	_add_box(st_head, Transform3D(Basis(), Vector3(-0.068, 0.08, -0.142)), Vector3(0.015, 0.015, 0.01), uv_glint)
	_add_box(st_head, Transform3D(Basis(), Vector3(0.075, 0.07, -0.135)), Vector3(0.038, 0.038, 0.02), uv_eye)
	_add_box(st_head, Transform3D(Basis(), Vector3(0.082, 0.08, -0.142)), Vector3(0.015, 0.015, 0.01), uv_glint)
	# Cozy Folded Beanie Brim
	_add_tapered_box(st_head, Transform3D(Basis(), Vector3(0.0, 0.17, 0.005)), Vector3(0.31, 0.09, 0.29), Vector3(0.32, 0.09, 0.30), uv_collar)
	# Slouchy Knit Beanie Dome (curving slightly back)
	_add_tapered_box(st_head, Transform3D(Basis(Vector3.RIGHT, 0.14), Vector3(0.0, 0.26, 0.04)), Vector3(0.28, 0.13, 0.28), Vector3(0.20, 0.13, 0.20), uv_hat)
	# Fluffy 6-sided Faceted Pom-Pom on top!
	_add_cylinder(st_head, Transform3D(Basis(), Vector3(0.0, 0.34, 0.07)), 0.062, 0.085, 6, uv_pom)
	st_head.index()

	_head_mesh = MeshInstance3D.new()
	_head_mesh.name = "HeadMesh"
	_head_mesh.mesh = st_head.commit()
	_head_mesh.material_override = body_mat
	_head_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_head_mesh.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_head_pivot.add_child(_head_mesh)

	# Remote Flashlight Beam Cone (zero GPU SpotLight3D cost!)
	_build_beam_cone()

	# -------------------------------------------------------------------------
	# 3. Articulated Left Arm & Stick Bundle
	# -------------------------------------------------------------------------
	_left_arm_pivot = Node3D.new()
	_left_arm_pivot.name = "LeftArmPivot"
	_left_arm_pivot.position = Vector3(-0.27, 0.14, 0.0) # Relative to torso pivot
	_torso_pivot.add_child(_left_arm_pivot)

	var st_l_arm := SurfaceTool.new()
	st_l_arm.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Parka Sleeve
	_add_tapered_box(st_l_arm, Transform3D(Basis(), Vector3(0.0, -0.16, 0.0)), Vector3(0.12, 0.30, 0.13), Vector3(0.14, 0.30, 0.15), uv_sleeve)
	# Woolen Wrist Cuff
	_add_box(st_l_arm, Transform3D(Basis(), Vector3(0.0, -0.32, 0.0)), Vector3(0.135, 0.06, 0.145), uv_collar)
	# Cozy Mitten with thumb
	_add_box(st_l_arm, Transform3D(Basis(), Vector3(0.0, -0.40, 0.0)), Vector3(0.11, 0.12, 0.12), uv_boots)
	_add_box(st_l_arm, Transform3D(Basis(Vector3.FORWARD, -0.35), Vector3(0.045, -0.38, -0.02)), Vector3(0.045, 0.065, 0.05), uv_boots)
	st_l_arm.index()

	_left_arm_mesh = MeshInstance3D.new()
	_left_arm_mesh.name = "LeftArmMesh"
	_left_arm_mesh.mesh = st_l_arm.commit()
	_left_arm_mesh.material_override = body_mat
	_left_arm_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_left_arm_mesh.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_left_arm_pivot.add_child(_left_arm_mesh)

	# 0..7 Stick Bundle in left arm crook
	_build_stick_bundle()

	# -------------------------------------------------------------------------
	# 4. Articulated Right Arm & Held Tool Anchor
	# -------------------------------------------------------------------------
	_right_arm_pivot = Node3D.new()
	_right_arm_pivot.name = "RightArmPivot"
	_right_arm_pivot.position = Vector3(0.27, 0.14, 0.0) # Relative to torso pivot
	_torso_pivot.add_child(_right_arm_pivot)

	var st_r_arm := SurfaceTool.new()
	st_r_arm.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Parka Sleeve
	_add_tapered_box(st_r_arm, Transform3D(Basis(), Vector3(0.0, -0.16, 0.0)), Vector3(0.12, 0.30, 0.13), Vector3(0.14, 0.30, 0.15), uv_sleeve)
	# Woolen Wrist Cuff
	_add_box(st_r_arm, Transform3D(Basis(), Vector3(0.0, -0.32, 0.0)), Vector3(0.135, 0.06, 0.145), uv_collar)
	# Cozy Mitten with thumb
	_add_box(st_r_arm, Transform3D(Basis(), Vector3(0.0, -0.40, 0.0)), Vector3(0.11, 0.12, 0.12), uv_boots)
	_add_box(st_r_arm, Transform3D(Basis(Vector3.FORWARD, 0.35), Vector3(-0.045, -0.38, -0.02)), Vector3(0.045, 0.065, 0.05), uv_boots)
	st_r_arm.index()

	_right_arm_mesh = MeshInstance3D.new()
	_right_arm_mesh.name = "RightArmMesh"
	_right_arm_mesh.mesh = st_r_arm.commit()
	_right_arm_mesh.material_override = body_mat
	_right_arm_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_right_arm_mesh.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_right_arm_pivot.add_child(_right_arm_mesh)

	# Held Tool Anchor in right mitten
	_tool_anchor = Node3D.new()
	_tool_anchor.name = "ToolAnchor"
	_tool_anchor.position = Vector3(0.0, -0.42, -0.05)
	_right_arm_pivot.add_child(_tool_anchor)

	# -------------------------------------------------------------------------
	# 5. Articulated Left & Right Legs (Trousers + Sock Cuffs + Hiking Boots)
	# -------------------------------------------------------------------------
	_left_leg_pivot = Node3D.new()
	_left_leg_pivot.name = "LeftLegPivot"
	_left_leg_pivot.position = Vector3(-0.13, 0.18, 0.0)
	add_child(_left_leg_pivot)

	var st_l_leg := SurfaceTool.new()
	st_l_leg.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Woolen Trousers
	_add_tapered_box(st_l_leg, Transform3D(Basis(), Vector3(0.0, -0.24, 0.0)), Vector3(0.14, 0.36, 0.16), Vector3(0.17, 0.36, 0.18), uv_pants)
	# Folded Sock Cuff
	_add_box(st_l_leg, Transform3D(Basis(), Vector3(0.0, -0.44, 0.01)), Vector3(0.155, 0.07, 0.175), uv_bedroll)
	# Sturdy Hiking Boot with toe cap
	_add_box(st_l_leg, Transform3D(Basis(), Vector3(0.0, -0.52, 0.02)), Vector3(0.15, 0.12, 0.22), uv_boots)
	_add_box(st_l_leg, Transform3D(Basis(), Vector3(0.0, -0.55, -0.08)), Vector3(0.13, 0.07, 0.08), uv_boots)
	st_l_leg.index()

	_left_leg_mesh = MeshInstance3D.new()
	_left_leg_mesh.name = "LeftLegMesh"
	_left_leg_mesh.mesh = st_l_leg.commit()
	_left_leg_mesh.material_override = body_mat
	_left_leg_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_left_leg_mesh.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_left_leg_pivot.add_child(_left_leg_mesh)

	_right_leg_pivot = Node3D.new()
	_right_leg_pivot.name = "RightLegPivot"
	_right_leg_pivot.position = Vector3(0.13, 0.18, 0.0)
	add_child(_right_leg_pivot)

	var st_r_leg := SurfaceTool.new()
	st_r_leg.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Woolen Trousers
	_add_tapered_box(st_r_leg, Transform3D(Basis(), Vector3(0.0, -0.24, 0.0)), Vector3(0.14, 0.36, 0.16), Vector3(0.17, 0.36, 0.18), uv_pants)
	# Folded Sock Cuff
	_add_box(st_r_leg, Transform3D(Basis(), Vector3(0.0, -0.44, 0.01)), Vector3(0.155, 0.07, 0.175), uv_bedroll)
	# Sturdy Hiking Boot with toe cap
	_add_box(st_r_leg, Transform3D(Basis(), Vector3(0.0, -0.52, 0.02)), Vector3(0.15, 0.12, 0.22), uv_boots)
	_add_box(st_r_leg, Transform3D(Basis(), Vector3(0.0, -0.55, -0.08)), Vector3(0.13, 0.07, 0.08), uv_boots)
	st_r_leg.index()

	_right_leg_mesh = MeshInstance3D.new()
	_right_leg_mesh.name = "RightLegMesh"
	_right_leg_mesh.mesh = st_r_leg.commit()
	_right_leg_mesh.material_override = body_mat
	_right_leg_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_right_leg_mesh.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_right_leg_pivot.add_child(_right_leg_mesh)

	# -------------------------------------------------------------------------
	# 6. Nameplate Billboard Label3D
	# -------------------------------------------------------------------------
	_name_label = Label3D.new()
	_name_label.name = "Nameplate"
	_name_label.position = Vector3(0.0, 1.28, 0.0)
	_name_label.text = _display_name
	_name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_name_label.font_size = 24
	_name_label.pixel_size = 0.0042
	_name_label.outline_size = 6
	_name_label.modulate = _slot_color.lerp(Color(0.98, 0.96, 0.90), 0.58)
	_name_label.outline_modulate = Color(0.05, 0.04, 0.03, 0.90)
	_name_label.visibility_range_end = 28.0
	_name_label.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	add_child(_name_label)

	# -------------------------------------------------------------------------
	# 7. Soft Ground Contact Drop Shadow AO Disc
	# -------------------------------------------------------------------------
	var sh_mesh := QuadMesh.new()
	sh_mesh.size = Vector2(1.18, 1.18)
	var sh_mm := MultiMesh.new()
	sh_mm.transform_format = MultiMesh.TRANSFORM_3D
	sh_mm.mesh = sh_mesh
	sh_mm.instance_count = 1
	sh_mm.set_instance_transform(0, Transform3D.IDENTITY)
	_drop_shadow_mat = ShaderMaterial.new()
	_drop_shadow_mat.shader = DROP_SHADOW_SHADER
	_drop_shadow_mat.set_shader_parameter("shadow_alpha", 0.72)

	_drop_shadow = MultiMeshInstance3D.new()
	_drop_shadow.name = "PuppetDropShadow"
	_drop_shadow.multimesh = sh_mm
	_drop_shadow.custom_aabb = sh_mesh.get_aabb()
	_drop_shadow.material_override = _drop_shadow_mat
	_drop_shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_drop_shadow.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_drop_shadow.top_level = true
	_drop_shadow.rotation.x = -PI * 0.5
	_drop_shadow.visible = false
	add_child(_drop_shadow)
	_shadow_accum = 1.0
	_last_shadow_pos = Vector3(9999.0, 9999.0, 9999.0)

	_register_unified_mats()


func _build_stick_bundle() -> void:
	var stick_mat := ShaderMaterial.new()
	stick_mat.shader = PUPPET_SHADER
	stick_mat.set_shader_parameter("saturation_day", 1.1)
	stick_mat.set_shader_parameter("saturation_night", 0.605)
	stick_mat.set_shader_parameter("brightness", 1.0)
	stick_mat.set_shader_parameter("sky_fill", 0.45)
	stick_mat.set_shader_parameter("shade_floor", 0.0)
	stick_mat.set_shader_parameter("contact_ao_strength", 0.0)
	stick_mat.set_shader_parameter("pickup_glow", false)
	stick_mat.set_shader_parameter("enable_wet_film", true)
	stick_mat.set_shader_parameter("wet_top_darken", 0.38)
	stick_mat.set_shader_parameter("wet_side_darken", 0.16)
	_unified_mats.append(stick_mat)

	var sticks_mm := MultiMesh.new()
	sticks_mm.transform_format = MultiMesh.TRANSFORM_3D
	sticks_mm.mesh = STICK_HAND_MESH
	sticks_mm.instance_count = 7
	sticks_mm.visible_instance_count = 0
	var stick_local_aabb := STICK_HAND_MESH.get_aabb()
	var bundle_aabb := AABB()
	for i in 7:
		var row := i % 3
		var col_idx := i / 3
		var pos := Vector3((float(row) - 1.0) * 0.045, float(col_idx) * 0.048 - 0.32, -0.06 - 0.02 * float(col_idx))
		var rot := Vector3(0.28 + float(row) * 0.08, 1.48 + float(col_idx) * 0.14, -0.22)
		var xf := Transform3D(Basis.from_euler(rot) * Basis.from_scale(Vector3(0.32, 0.32, 0.32)), pos)
		sticks_mm.set_instance_transform(i, xf)
		var xbox := xf * stick_local_aabb
		bundle_aabb = xbox if i == 0 else bundle_aabb.merge(xbox)

	_sticks_mmi = MultiMeshInstance3D.new()
	_sticks_mmi.name = "RemoteSticksMMI"
	_sticks_mmi.multimesh = sticks_mm
	_sticks_mmi.custom_aabb = bundle_aabb.grow(0.05)
	_sticks_mmi.material_override = stick_mat
	_sticks_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_sticks_mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_left_arm_pivot.add_child(_sticks_mmi)


func _build_beam_cone() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs: int = 8
	var z_near: float = -0.38
	var z_far: float = -6.2
	var r_near: float = 0.048
	var r_far: float = 1.75
	for i in segs:
		var a0: float = TAU * float(i) / float(segs)
		var a1: float = TAU * float(i + 1) / float(segs)
		var c0 := cos(a0); var s0 := sin(a0)
		var c1 := cos(a1); var s1 := sin(a1)
		var p0 := Vector3(c0 * r_near, s0 * r_near, z_near)
		var p1 := Vector3(c1 * r_near, s1 * r_near, z_near)
		var p2 := Vector3(c0 * r_far, s0 * r_far, z_far)
		var p3 := Vector3(c1 * r_far, s1 * r_far, z_far)
		var n0 := Vector3(c0, s0, 0.22).normalized()
		var n1 := Vector3(c1, s1, 0.22).normalized()
		for vert_data in [
			[p0, n0, Vector2(0.0, 0.0)], [p2, n0, Vector2(0.0, 1.0)], [p1, n1, Vector2(1.0, 0.0)],
			[p1, n1, Vector2(1.0, 0.0)], [p2, n0, Vector2(0.0, 1.0)], [p3, n1, Vector2(1.0, 1.0)],
		]:
			st.set_normal(vert_data[1])
			st.set_uv(vert_data[2])
			st.add_vertex(vert_data[0])
	st.index()

	var beam_mesh_res := st.commit()
	var beam_mm := MultiMesh.new()
	beam_mm.transform_format = MultiMesh.TRANSFORM_3D
	beam_mm.mesh = beam_mesh_res
	beam_mm.instance_count = 1
	beam_mm.set_instance_transform(0, Transform3D.IDENTITY)

	var beam_shader := Shader.new()
	beam_shader.code = """
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled;
global uniform vec4 global_ambient_color;
global uniform vec4 global_fog_color;
global uniform vec4 global_weather;
global uniform float global_rtx_strength;
void fragment() {
	float night = clamp(global_ambient_color.a, 0.0, 1.0);
	float mist = clamp(global_weather.r * 0.8 + global_weather.g * 0.45, 0.0, 1.0);
	float omv = clamp(1.0 - UV.y, 0.0, 1.0);
	float axial = smoothstep(0.0, 0.14, UV.y) * (omv * omv);
	float nv = clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0);
	float rim = smoothstep(0.04, 0.36, nv);
	float strength = mix(0.055, 0.145, max(night, mist * 0.85)) * mix(0.45, 1.0, clamp(global_rtx_strength, 0.0, 1.0));
	float fend = max(global_fog_color.a, 1.0);
	float fog_fade = 1.0 - smoothstep(fend * 0.45, fend, length(VERTEX));
	ALBEDO = vec3(1.0, 0.93, 0.80) * (axial * rim * strength * fog_fade);
}
"""
	_beam_mat = ShaderMaterial.new()
	_beam_mat.shader = beam_shader

	_beam_mesh = MultiMeshInstance3D.new()
	_beam_mesh.name = "_RemoteFlashlightBeam"
	_beam_mesh.multimesh = beam_mm
	_beam_mesh.custom_aabb = beam_mesh_res.get_aabb()
	_beam_mesh.material_override = _beam_mat
	_beam_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beam_mesh.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_beam_mesh.visible = false
	_head_pivot.add_child(_beam_mesh)


func _enter_tree() -> void:
	_register_unified_mats()


func _get_time_manager() -> Node:
	if (_time_mgr == null or not is_instance_valid(_time_mgr)) and is_inside_tree():
		_time_mgr = get_node_or_null("/root/Main/TimeManager")
	return _time_mgr


func _get_campfire() -> Node3D:
	if (_campfire_ref == null or not is_instance_valid(_campfire_ref)) and is_inside_tree():
		var main := get_tree().root.find_child("Main", true, false)
		if main != null:
			_campfire_ref = main.find_child("Campfire", true, false) as Node3D
	return _campfire_ref


func _register_unified_mats() -> void:
	var tm := _get_time_manager()
	if tm == null or not tm.has_method("register_unified_material"):
		return
	for m in _unified_mats:
		tm.call("register_unified_material", m)


func set_identity_appearance(p_slot_color: Color, p_name: String) -> void:
	_display_name = p_name
	if not p_slot_color.is_equal_approx(_slot_color):
		build(p_slot_color, p_name)
	elif _name_label != null:
		_name_label.text = _display_name


func set_display_name(p_name: String) -> void:
	_display_name = p_name
	if _name_label != null:
		_name_label.text = p_name


func set_held_item(slot_idx: int) -> void:
	if _tool_anchor == null:
		return
	if _held_tool_mesh == null:
		_held_tool_mesh = MeshInstance3D.new()
		_held_tool_mesh.name = "RemoteHeldTool"
		_held_tool_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_held_tool_mesh.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		_tool_anchor.add_child(_held_tool_mesh)

	if slot_idx == 1: # Harvest Pole
		var staff_mesh := load("res://models/game_ready/harvest_pole.tres") as Mesh
		if staff_mesh != null:
			_held_tool_mesh.mesh = staff_mesh
			_held_tool_mesh.position = Vector3(0.02, -0.45, -0.15)
			_held_tool_mesh.rotation_degrees = Vector3(-35.0, 0.0, 10.0)
			_held_tool_mesh.scale = Vector3(0.55, 0.55, 0.55)
			_held_tool_mesh.material_override = null
		_held_tool_mesh.visible = true
	elif slot_idx == 2: # Water Bucket
		var bucket_mesh := load("res://scene/items/bucket.tscn")
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.12; cyl.bottom_radius = 0.09; cyl.height = 0.20; cyl.radial_segments = 6
		_held_tool_mesh.mesh = cyl
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
		m.albedo_color = Color(0.42, 0.32, 0.22)
		_held_tool_mesh.material_override = m
		_held_tool_mesh.position = Vector3(0.0, -0.10, -0.05)
		_held_tool_mesh.rotation_degrees = Vector3.ZERO
		_held_tool_mesh.scale = Vector3.ONE
		_held_tool_mesh.visible = true
	elif slot_idx == 3: # Fishing Rod
		var rod_mesh := load("res://models/game_ready/fishing_rod.tres") as Mesh
		if rod_mesh != null:
			_held_tool_mesh.mesh = rod_mesh
			_held_tool_mesh.position = Vector3(0.04, -0.32, -0.10)
			_held_tool_mesh.rotation_degrees = Vector3(-45.0, 15.0, -10.0)
			_held_tool_mesh.scale = Vector3(0.65, 0.65, 0.65)
			_held_tool_mesh.material_override = null
		_held_tool_mesh.visible = true
	elif slot_idx == 5: # Roasted Fruit
		var sph := SphereMesh.new()
		sph.radius = 0.08; sph.height = 0.16; sph.radial_segments = 6; sph.rings = 4
		_held_tool_mesh.mesh = sph
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
		m.albedo_color = Color(0.68, 0.38, 0.18)
		_held_tool_mesh.material_override = m
		_held_tool_mesh.position = Vector3(0.0, 0.0, -0.05)
		_held_tool_mesh.rotation_degrees = Vector3.ZERO
		_held_tool_mesh.scale = Vector3.ONE
		_held_tool_mesh.visible = true
	elif slot_idx == 7: # Raw Fish
		var f_mesh := load("res://models/game_ready/fish_trout.tres") as Mesh
		if f_mesh != null:
			_held_tool_mesh.mesh = f_mesh
			_held_tool_mesh.position = Vector3(0.0, -0.08, -0.08)
			_held_tool_mesh.rotation_degrees = Vector3(45.0, 0.0, 85.0)
			_held_tool_mesh.scale = Vector3(0.55, 0.55, 0.55)
			_held_tool_mesh.material_override = null
		_held_tool_mesh.visible = true
	elif slot_idx == 8: # Cooked Fish
		var cf_mesh := load("res://models/game_ready/fish_cooked.tres") as Mesh
		if cf_mesh != null:
			_held_tool_mesh.mesh = cf_mesh
			_held_tool_mesh.position = Vector3(0.0, -0.08, -0.08)
			_held_tool_mesh.rotation_degrees = Vector3(45.0, 0.0, 85.0)
			_held_tool_mesh.scale = Vector3(0.55, 0.55, 0.55)
			_held_tool_mesh.material_override = null
		_held_tool_mesh.visible = true
	else:
		_held_tool_mesh.visible = false


func trigger_landing_impact(intensity: float = 1.0) -> void:
	_land_squash = clampf(intensity, 0.0, 2.0)


# -----------------------------------------------------------------------------
# Living Procedural Animation Pipeline
# -----------------------------------------------------------------------------
func update_pose(
	delta: float,
	pitch_rad: float,
	flash_on: bool,
	crouching: bool,
	swimming: bool,
	sprinting: bool,
	moving: bool,
	stick_count: int
) -> void:
	_idle_time += delta
	var smooth_dt := minf(delta, 0.05)

	# 1. Turn banking / Angular lean
	var cur_yaw: float = global_rotation.y if is_inside_tree() else rotation.y
	var raw_dyaw := angle_difference(_last_yaw, cur_yaw) / maxf(smooth_dt, 0.001)
	_last_yaw = cur_yaw
	_yaw_velocity = lerpf(_yaw_velocity, raw_dyaw, smooth_dt * 8.0)
	var bank_lean := clampf(-_yaw_velocity * 0.045, -0.22, 0.22)

	# 2. Crouching & Landing compression
	_crouch_blend = move_toward(_crouch_blend, 1.0 if (crouching and not swimming) else 0.0, smooth_dt * 9.0)
	if _land_squash > 0.001:
		_land_squash = move_toward(_land_squash, 0.0, smooth_dt * 6.5)

	# 3. Campfire Warming Gesture Check
	var cf := _get_campfire()
	var near_fire := false
	if cf != null and is_instance_valid(cf) and is_inside_tree():
		var d2_fire := global_position.distance_squared_to(cf.global_position)
		if d2_fire < 20.25: # Within 4.5m
			var to_fire := (cf.global_position - global_position).normalized()
			var facing := (-global_transform.basis.z).dot(to_fire)
			if facing > 0.25 and not moving:
				near_fire = true
	_warmth_blend = move_toward(_warmth_blend, 1.0 if near_fire else 0.0, smooth_dt * 3.5)

	# 4. Deep Night Cold Shiver (if away from fire)
	var tm := _get_time_manager()
	var is_freezing := false
	if tm != null:
		var n_val: float = float(tm.get("_s_night"))
		if n_val > 0.55 and not near_fire and not swimming:
			is_freezing = true
	_shiver_blend = move_toward(_shiver_blend, 1.0 if is_freezing else 0.0, smooth_dt * 4.0)
	var shiver := sin(_idle_time * 26.0) * (0.02 * _shiver_blend)

	# 5. Locomotion Cadence & Stride
	var stride_speed := 13.5 if sprinting else 8.5
	var stride_amp := 0.65 if sprinting else 0.45
	var arm_amp := 0.55 if sprinting else 0.38
	var torso_bounce := 0.0
	if moving and not swimming:
		_walk_phase += smooth_dt * stride_speed
		torso_bounce = absf(sin(_walk_phase)) * (0.042 if sprinting else 0.024)
	else:
		_walk_phase = move_toward(_walk_phase, roundf(_walk_phase / PI) * PI, smooth_dt * 12.0)

	# 6. Torso Organic Breathing & Weight Shift
	if _torso_pivot != null:
		var breath := sin(_idle_time * 2.2) * 0.016
		var c_drop := -0.28 * _crouch_blend
		var s_squash := -0.06 * _land_squash
		_torso_pivot.position.y = 0.44 + c_drop + s_squash + torso_bounce + breath
		_torso_pivot.rotation.z = bank_lean
		_torso_pivot.rotation.x = 0.08 if sprinting else (0.03 if moving else breath * 0.4)
		_torso_pivot.scale = Vector3(1.0 + breath * 0.4, 1.0 - breath * 0.3, 1.0 + breath * 0.5)

	# 7. Head Look, Pitch & Curious Idle Glances
	if _head_pivot != null:
		var curious_yaw := sin(_idle_time * 0.45) * 0.09 * (1.0 - clampf(_warmth_blend + (1.0 if moving else 0.0), 0.0, 1.0))
		var curious_pitch := cos(_idle_time * 0.38) * 0.04 * (1.0 - clampf(_warmth_blend + (1.0 if moving else 0.0), 0.0, 1.0))
		_head_pivot.rotation.x = clampf(pitch_rad + curious_pitch, deg_to_rad(-82.0), deg_to_rad(82.0))
		_head_pivot.rotation.y = curious_yaw
		_head_pivot.rotation.z = -bank_lean * 0.5

	# 8. Scarf Tails Physics (reacts to wind and motion)
	if _scarf_pivot != null:
		var g_x: float = global_position.x if is_inside_tree() else position.x
		var wind_pull := sin(_idle_time * 3.8 + g_x * 0.5) * 0.18
		var speed_drag := 0.28 if sprinting else (0.12 if moving else 0.0)
		_scarf_pivot.rotation.x = speed_drag + wind_pull * 0.6
		_scarf_pivot.rotation.z = -bank_lean * 1.2 + wind_pull * 0.4

	# 9. Articulated Legs: Alternating Strides & Foot Lift
	if _left_leg_pivot != null and _right_leg_pivot != null:
		if swimming:
			var swim_kick := sin(_idle_time * 7.0) * 0.45
			_left_leg_pivot.rotation = Vector3(1.2 + swim_kick, 0.0, -0.1)
			_right_leg_pivot.rotation = Vector3(1.2 - swim_kick, 0.0, 0.1)
			_left_leg_pivot.position.y = 0.18 - 0.25 * _crouch_blend
			_right_leg_pivot.position.y = 0.18 - 0.25 * _crouch_blend
		else:
			var l_stride := sin(_walk_phase) * stride_amp
			var r_stride := -sin(_walk_phase) * stride_amp
			var c_leg_bend := 0.45 * _crouch_blend
			_left_leg_pivot.rotation.x = l_stride - c_leg_bend
			_right_leg_pivot.rotation.x = r_stride - c_leg_bend
			_left_leg_pivot.rotation.z = -bank_lean * 0.4
			_right_leg_pivot.rotation.z = -bank_lean * 0.4
			_left_leg_pivot.position.y = 0.18 - 0.22 * _crouch_blend
			_right_leg_pivot.position.y = 0.18 - 0.22 * _crouch_blend

	# 10. Articulated Arms: Locomotion Swing, Campfire Warming & Tool Holding
	if _left_arm_pivot != null and _right_arm_pivot != null:
		var has_held_tool := (_held_tool_mesh != null and _held_tool_mesh.visible)
		if _warmth_blend > 0.02:
			# Both mittens raised forward in front of chest soaking in fire warmth
			var w_rot_x := lerpf(0.0, -0.72, _warmth_blend)
			var w_rot_y_l := lerpf(0.0, 0.28, _warmth_blend)
			var w_rot_y_r := lerpf(0.0, -0.28, _warmth_blend)
			_left_arm_pivot.rotation = Vector3(w_rot_x, w_rot_y_l, 0.15)
			_right_arm_pivot.rotation = Vector3(w_rot_x, w_rot_y_r, -0.15)
		else:
			# Left Arm: opposes right leg, cradles sticks
			var l_swing := -sin(_walk_phase) * arm_amp if moving else (shiver * 0.8)
			var stick_tuck := 0.25 if (stick_count > 0) else 0.0
			_left_arm_pivot.rotation = Vector3(l_swing - stick_tuck, stick_tuck * 0.6, 0.08 + shiver)

			# Right Arm: holds flashlight or active tool, or swings naturally
			if flash_on or has_held_tool:
				# Aim arm forward with pitch
				var arm_aim_x := clampf(pitch_rad * 0.65 - 0.42, -1.2, 0.6)
				_right_arm_pivot.rotation = Vector3(arm_aim_x, -0.14, -0.06 + shiver)
			else:
				var r_swing := sin(_walk_phase) * arm_amp if moving else (shiver * 0.8)
				_right_arm_pivot.rotation = Vector3(r_swing, 0.0, -0.08 + shiver)

	# 11. Flashlight Beam Visibility
	if _beam_mesh != null and _beam_mesh.visible != flash_on:
		_beam_mesh.visible = flash_on

	# 12. Stick Count Sync
	if stick_count != _last_sticks:
		_last_sticks = stick_count
		if _sticks_mmi != null and _sticks_mmi.multimesh != null:
			_sticks_mmi.multimesh.visible_instance_count = clampi(stick_count, 0, 7)

	# 13. Nameplate Billboard Fog Fade
	if _name_label != null:
		_name_label.position.y = lerpf(1.28, 0.88, _crouch_blend)
		_fade_accum += smooth_dt
		if _fade_accum >= 0.25:
			_fade_accum = 0.0
			if _cam_cached == null or not is_instance_valid(_cam_cached):
				var vp := get_viewport()
				_cam_cached = vp.get_camera_3d() if vp != null else null
			if _cam_cached != null:
				var cam_p := _cam_cached.global_position
				var d := cam_p.distance_to(global_position)
				var a := 1.0 - clampf((d - 16.0) / 10.0, 0.0, 1.0)
				var base_c := _slot_color.lerp(Color(0.98, 0.96, 0.90), 0.58)
				var ol_c := Color(0.05, 0.04, 0.03)
				if tm != null and tm.has_method("compute_fog_at"):
					var fog_res: Color = tm.call("compute_fog_at", _name_label.global_position, cam_p)
					var fc := Color(fog_res.r, fog_res.g, fog_res.b)
					var fa := fog_res.a
					base_c = base_c.lerp(fc, fa)
					ol_c = ol_c.lerp(fc, fa * 0.85)
				_name_label.modulate = Color(base_c.r, base_c.g, base_c.b, a)
				_name_label.outline_modulate = Color(ol_c.r, ol_c.g, ol_c.b, 0.90 * a)

	_update_drop_shadow(smooth_dt, swimming)


func _update_drop_shadow(delta: float, swimming: bool) -> void:
	if _drop_shadow == null or not is_instance_valid(_drop_shadow):
		return
	if swimming or not is_inside_tree() or not is_visible_in_tree():
		if _drop_shadow.visible:
			_drop_shadow.visible = false
		return
	var cur_pos := global_position
	_shadow_accum += delta
	if _shadow_accum < 0.055 and cur_pos.distance_squared_to(_last_shadow_pos) < 0.0009:
		return
	_shadow_accum = 0.0
	_last_shadow_pos = cur_pos

	var w3d := get_world_3d()
	if w3d == null: return
	var ss := w3d.direct_space_state
	if ss == null: return
	var q := PhysicsRayQueryParameters3D.create(cur_pos + Vector3(0.0, 0.25, 0.0), cur_pos + Vector3(0.0, -4.5, 0.0))
	q.collide_with_areas = false
	q.collide_with_bodies = true
	q.collision_mask = 1
	var p := get_parent()
	if p is CollisionObject3D:
		q.exclude = [(p as CollisionObject3D).get_rid()]
	var hit := ss.intersect_ray(q)
	if hit.is_empty():
		if _drop_shadow.visible: _drop_shadow.visible = false
		return

	var hit_pos: Vector3 = hit["position"]
	var hit_norm: Vector3 = hit.get("normal", Vector3.UP)
	var feet_y := cur_pos.y - 1.0
	var height_above := maxf(0.0, feet_y - hit_pos.y)
	if height_above >= 3.2:
		if _drop_shadow.visible: _drop_shadow.visible = false
		return

	var h_fade := clampf(1.0 - height_above / 3.2, 0.0, 1.0)
	h_fade *= h_fade
	var n := hit_norm.normalized() if hit_norm.y > 0.35 else Vector3.UP
	var bx := Vector3(1.0, 0.0, 0.0)
	var by := n.cross(bx).normalized()
	bx = by.cross(n).normalized()
	var s := lerpf(1.0, 0.72, height_above / 3.2)
	_drop_shadow.global_position = hit_pos + n * 0.025
	_drop_shadow.global_basis = Basis(bx, by, n) * Basis.from_scale(Vector3(s, s, 1.0))
	if _drop_shadow_mat != null:
		_drop_shadow_mat.set_shader_parameter("shadow_alpha", 0.72 * h_fade)
	_drop_shadow.visible = true


# -----------------------------------------------------------------------------
# Hand-Crafted Low-Poly Geometry Builders
# -----------------------------------------------------------------------------
static func _swatch_uv(col: int, row: int) -> Vector2:
	return Vector2((float(col) * 8.0 + 4.0) / 256.0, (96.0 + float(row) * 8.0 + 4.0) / 128.0)


static func _slot_index_for_color(c: Color) -> int:
	var best_idx := 0
	var best_d2 := INF
	for i in SLOT_COLORS.size():
		var sc: Color = SLOT_COLORS[i]
		var dr := c.r - sc.r; var dg := c.g - sc.g; var db := c.b - sc.b
		var d2 := dr * dr + dg * dg + db * db
		if d2 < best_d2:
			best_d2 = d2
			best_idx = i
	return best_idx


func _add_box(st: SurfaceTool, xform: Transform3D, size: Vector3, uv: Vector2) -> void:
	_add_tapered_box(st, xform, size, size, uv)


func _add_tapered_box(st: SurfaceTool, xform: Transform3D, size_top: Vector3, size_bottom: Vector3, uv: Vector2) -> void:
	var htx := size_top.x * 0.5; var hty := size_top.y * 0.5; var htz := size_top.z * 0.5
	var hbx := size_bottom.x * 0.5; var hby := size_bottom.y * 0.5; var hbz := size_bottom.z * 0.5
	var pts := [
		Vector3(-hbx, -hby, -hbz), Vector3(hbx, -hby, -hbz), Vector3(htx, hty, -htz), Vector3(-htx, hty, -htz),
		Vector3(-hbx, -hby, hbz), Vector3(hbx, -hby, hbz), Vector3(htx, hty, htz), Vector3(-htx, hty, htz),
	]
	var faces := [
		[0, 1, 2, 3, Vector3(0, 0, -1)],
		[5, 4, 7, 6, Vector3(0, 0, 1)],
		[4, 0, 3, 7, Vector3(-1, 0, 0)],
		[1, 5, 6, 2, Vector3(1, 0, 0)],
		[3, 2, 6, 7, Vector3(0, 1, 0)],
		[4, 5, 1, 0, Vector3(0, -1, 0)],
	]
	for f in faces:
		var n: Vector3 = (xform.basis * (f[4] as Vector3)).normalized()
		var v0: Vector3 = xform * pts[f[0]]
		var v1: Vector3 = xform * pts[f[1]]
		var v2: Vector3 = xform * pts[f[2]]
		var v3: Vector3 = xform * pts[f[3]]
		for idx_v in [v0, v1, v2, v0, v2, v3]:
			st.set_normal(n)
			st.set_uv(uv)
			st.add_vertex(idx_v)


func _add_cylinder(st: SurfaceTool, xform: Transform3D, radius: float, height: float, segs: int, uv: Vector2) -> void:
	var hh := height * 0.5
	for i in segs:
		var a0: float = TAU * float(i) / float(segs)
		var a1: float = TAU * float(i + 1) / float(segs)
		var c0 := cos(a0); var s0 := sin(a0)
		var c1 := cos(a1); var s1 := sin(a1)
		var p0 := xform * Vector3(c0 * radius, -hh, s0 * radius)
		var p1 := xform * Vector3(c1 * radius, -hh, s1 * radius)
		var p2 := xform * Vector3(c0 * radius, hh, s0 * radius)
		var p3 := xform * Vector3(c1 * radius, hh, s1 * radius)
		var n := (xform.basis * Vector3((c0 + c1) * 0.5, 0.0, (s0 + s1) * 0.5)).normalized()
		for v in [p0, p1, p2, p1, p3, p2]:
			st.set_normal(n)
			st.set_uv(uv)
			st.add_vertex(v)
		# Caps
		var n_top := (xform.basis * Vector3.UP).normalized()
		var n_bot := (xform.basis * Vector3.DOWN).normalized()
		var top_c := xform * Vector3(0.0, hh, 0.0)
		var bot_c := xform * Vector3(0.0, -hh, 0.0)
		for v in [top_c, p2, p3]:
			st.set_normal(n_top)
			st.set_uv(uv)
			st.add_vertex(v)
		for v in [bot_c, p1, p0]:
			st.set_normal(n_bot)
			st.set_uv(uv)
			st.add_vertex(v)


func _clear_children() -> void:
	for c in get_children():
		remove_child(c)
		c.queue_free()
	_torso_pivot = null
	_torso_mesh = null
	_head_pivot = null
	_head_mesh = null
	_left_arm_pivot = null
	_left_arm_mesh = null
	_right_arm_pivot = null
	_right_arm_mesh = null
	_left_leg_pivot = null
	_left_leg_mesh = null
	_right_leg_pivot = null
	_right_leg_mesh = null
	_scarf_pivot = null
	_scarf_mesh = null
	_beam_mesh = null
	_sticks_mmi = null
	_last_sticks = -1
	_unified_mats.clear()
	_name_label = null
	_drop_shadow = null
	_drop_shadow_mat = null
