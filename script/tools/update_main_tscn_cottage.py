import sys

tscn_path = 'scene/main.tscn'
with open(tscn_path, 'r', encoding='utf-8') as f:
    text = f.read()

# 1. Add ext resources
ext_res = '''[ext_resource type="Script" path="res://script/world/cottage_door.gd" id="44_cottage_door_script"]
[ext_resource type="ArrayMesh" path="res://models/game_ready/cottage_door.tres" id="45_cottage_door_mesh"]
[ext_resource type="Script" path="res://script/world/cottage_window.gd" id="46_cottage_window_script"]
[ext_resource type="ArrayMesh" path="res://models/game_ready/cottage_window.tres" id="47_cottage_window_mesh"]
'''

if '44_cottage_door_script' not in text:
    anchor = '[ext_resource type="ArrayMesh" path="res://models/game_ready/cottage.tres" id="43_cottage"]\n'
    if anchor in text:
        text = text.replace(anchor, anchor + ext_res)
        print("Added ext_resources")
    else:
        print("Anchor not found for ext_resources")
        sys.exit(1)

# 2. Add sub resource for door collision box
sub_res = '''[sub_resource type="BoxShape3D" id="BoxShape3D_cottage_door"]
size = Vector3(1.04, 1.84, 0.08)

'''
if 'BoxShape3D_cottage_door' not in text:
    anchor_sub = '[sub_resource type="BoxShape3D" id="BoxShape3D_cottage_floor"]'
    text = text.replace(anchor_sub, sub_res + anchor_sub)
    print("Added sub_resource BoxShape3D_cottage_door")

# 3. Add CottageDoor and CottageWindow nodes under House
door_nodes = '''
[node name="CottageDoor" type="Node3D" parent="House"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, -0.52, 1.15, 1.8)
script = ExtResource("44_cottage_door_script")

[node name="MeshInstance3D" type="MeshInstance3D" parent="House/CottageDoor"]
material_override = SubResource("ShaderMaterial_house1")
cast_shadow = 0
mesh = ExtResource("45_cottage_door_mesh")

[node name="StaticBody3D" type="StaticBody3D" parent="House/CottageDoor"]

[node name="CollisionShape3D" type="CollisionShape3D" parent="House/CottageDoor/StaticBody3D"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0.52, 0, 0)
shape = SubResource("BoxShape3D_cottage_door")

[node name="CottageWindow" type="Node3D" parent="House"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 2, 1.5, -1.02)
script = ExtResource("46_cottage_window_script")

[node name="MeshInstance3D" type="MeshInstance3D" parent="House/CottageWindow"]
material_override = SubResource("ShaderMaterial_house1")
cast_shadow = 0
mesh = ExtResource("47_cottage_window_mesh")
'''

if 'name="CottageDoor"' not in text:
    anchor_house = 'shape = SubResource("BoxShape3D_cottage_roof")\n\n[node name="FoliageBatches"'
    target_replace = 'shape = SubResource("BoxShape3D_cottage_roof")' + door_nodes + '\n[node name="FoliageBatches"'
    if anchor_house in text:
        text = text.replace(anchor_house, target_replace, 1)
        print("Added CottageDoor and CottageWindow nodes")
    else:
        print("Anchor for House nodes not found")
        sys.exit(1)

with open(tscn_path, 'w', encoding='utf-8') as f:
    f.write(text)

print("Saved scene/main.tscn successfully")
