import re

tscn_path = "scene/main.tscn"
with open(tscn_path, "r", encoding="utf-8") as f:
    text = f.read()

# 1. Update ExtResource 43_plank -> 43_cottage
text = text.replace(
    '[ext_resource type="ArrayMesh" path="res://models/game_ready/plank_floor.tres" id="43_plank"]',
    '[ext_resource type="ArrayMesh" path="res://models/game_ready/cottage.tres" id="43_cottage"]'
)

# 2. Update ShaderMaterial_house1: use_local_albedo = false, remove albedo_texture
text = text.replace(
    'shader_parameter/use_local_albedo = true\nshader_parameter/albedo_texture = ExtResource("44_plank_pal")',
    'shader_parameter/use_local_albedo = false'
)

# 3. Update MultiMesh_house1 -> ArrayMesh or directly configure House node
# Let's see how House is defined
house_pattern = r'\[node name="House" type="MultiMeshInstance3D" parent="\." groups=\["game_obj"\]\][\s\S]*?\[node name="FoliageBatches"'
m_house = re.search(house_pattern, text)
if m_house:
    print("Found House node block!")
    
# Replace MultiMesh_house1 sub_resource if present, or replace the House node block
new_house_block = """[node name="House" type="MeshInstance3D" parent="." groups=["game_obj"]]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, -22, 9.3, -20)
material_override = SubResource("ShaderMaterial_house1")
custom_aabb = AABB(-2.5, -1.2, -3.2, 5, 5.2, 6.8)
mesh = ExtResource("43_cottage")

[node name="StaticBody3D" type="StaticBody3D" parent="House"]

[node name="ColFloor" type="CollisionShape3D" parent="House/StaticBody3D"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0.1, 0.2)
shape = SubResource("BoxShape3D_cottage_floor")

[node name="ColBack" type="CollisionShape3D" parent="House/StaticBody3D"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 1.3, -2.75)
shape = SubResource("BoxShape3D_cottage_back")

[node name="ColLeft" type="CollisionShape3D" parent="House/StaticBody3D"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, -2, 1.3, -0.475)
shape = SubResource("BoxShape3D_cottage_left")

[node name="ColRight" type="CollisionShape3D" parent="House/StaticBody3D"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 2, 1.3, -0.475)
shape = SubResource("BoxShape3D_cottage_right")

[node name="ColFrontL" type="CollisionShape3D" parent="House/StaticBody3D"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, -1.275, 1.3, 1.8)
shape = SubResource("BoxShape3D_cottage_front_l")

[node name="ColFrontR" type="CollisionShape3D" parent="House/StaticBody3D"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 1.275, 1.3, 1.8)
shape = SubResource("BoxShape3D_cottage_front_r")

[node name="ColRoofL" type="CollisionShape3D" parent="House/StaticBody3D"]
transform = Transform3D(0.8480481, -0.52991926, 0, 0.52991926, 0.8480481, 0, 0, 0, 1, -1.21, 3.02, 0.2)
shape = SubResource("BoxShape3D_cottage_roof")

[node name="ColRoofR" type="CollisionShape3D" parent="House/StaticBody3D"]
transform = Transform3D(0.8480481, 0.52991926, 0, -0.52991926, 0.8480481, 0, 0, 0, 1, 1.21, 3.02, 0.2)
shape = SubResource("BoxShape3D_cottage_roof")

[node name="FoliageBatches" """

text = re.sub(house_pattern, new_house_block, text)

# Add sub_resources for cottage colliders
sub_resources_cottage = """[sub_resource type="BoxShape3D" id="BoxShape3D_cottage_floor"]
size = Vector3(4.28, 0.24, 6.05)

[sub_resource type="BoxShape3D" id="BoxShape3D_cottage_back"]
size = Vector3(3.9, 2.15, 0.2)

[sub_resource type="BoxShape3D" id="BoxShape3D_cottage_left"]
size = Vector3(0.2, 2.15, 4.55)

[sub_resource type="BoxShape3D" id="BoxShape3D_cottage_right"]
size = Vector3(0.2, 2.15, 4.55)

[sub_resource type="BoxShape3D" id="BoxShape3D_cottage_front_l"]
size = Vector3(1.45, 2.15, 0.2)

[sub_resource type="BoxShape3D" id="BoxShape3D_cottage_front_r"]
size = Vector3(1.45, 2.15, 0.2)

[sub_resource type="BoxShape3D" id="BoxShape3D_cottage_roof"]
size = Vector3(2.65, 0.16, 6.6)
"""

# Insert before ShaderMaterial_house1
text = text.replace('[sub_resource type="ShaderMaterial" id="ShaderMaterial_house1"]', sub_resources_cottage + '\n[sub_resource type="ShaderMaterial" id="ShaderMaterial_house1"]')

# 4. Update Campfire transform:
# transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, -19.5, 9.502075, -18.5) -> (-18.0, 7.914, -20.5)
text = text.replace(
    '[node name="Campfire" type="Node3D" parent="."]\ntransform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, -19.5, 9.502075, -18.5)',
    '[node name="Campfire" type="Node3D" parent="."]\ntransform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, -18, 7.914, -20.5)'
)

# 5. Update CampfireSmokePlume transform:
# transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, -19.5, 10.22, -18.5) -> (-18.0, 8.634, -20.5)
text = text.replace(
    '[node name="CampfireSmokePlume" type="MeshInstance3D" parent="terrain12x12/Chunk_0_0/Chunk_0_0_col/LandmarkNavigation"]\ntransform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, -19.5, 10.22, -18.5)',
    '[node name="CampfireSmokePlume" type="MeshInstance3D" parent="terrain12x12/Chunk_0_0/Chunk_0_0_col/LandmarkNavigation"]\ntransform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, -18, 8.634, -20.5)'
)

with open(tscn_path, "w", encoding="utf-8") as f:
    f.write(text)

print("Updated scene/main.tscn successfully!")
