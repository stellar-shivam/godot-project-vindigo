import os
import math
from PIL import Image, ImageDraw

def get_next_power_of_2(target):
    return 1 if target <= 0 else 2**(int(target) - 1).bit_length()

def build_master_ui_system():
    # Paths based on your project structure
    project_root = r"C:\Users\HP\Documents\project-vindigo-attempt-2"
    texture_dir = os.path.join(project_root, "texture")
    scene_dir = os.path.join(project_root, "scene")
    
    os.makedirs(texture_dir, exist_ok=True)
    os.makedirs(scene_dir, exist_ok=True)
    
    atlas_filename = "ui_master_atlas.png"
    atlas_path_full = os.path.join(texture_dir, atlas_filename)
    scene_path = os.path.join(scene_dir, "ui_new.tscn")
    
    cell_size = 256
    
    # Define all UI elements to be generated and packed into the atlas grid in strict order
    # Index 0: 9-Slice Panel Base
    # Index 1: Joystick Base
    # Index 2: Joystick Tip
    # Index 3: Jump Icon
    # Index 4: Use / Hand Icon
    # Index 5: Crouch Icon
    # Index 6: Hotbar Slot Box
    # Index 7: Heart Icon (Health)
    # Index 8: Hunger Icon
    # Index 9: Water Icon
    # Index 10: Stamina Icon
    # Index 11: Temperature Icon
    # Index 12: Meter Bar Background Track
    # Index 13: Neutral Slide Fill Track (Color-codeable)
    total_elements = 14
    
    cells_per_side = math.ceil(math.sqrt(total_elements))
    min_pixel_size = cells_per_side * cell_size
    atlas_size = get_next_power_of_2(min_pixel_size)
    
    print(f"Generating Master Atlas ({atlas_size}x{atlas_size}) and packing all UI elements...")
    
    # 1. CREATE ATLAS CANVAS
    atlas = Image.new("RGBA", (atlas_size, atlas_size), (0, 0, 0, 0))
    draw = ImageDraw.Draw(atlas)
    
    # Helper to draw elements into grid cells and record their exact coordinates
    grid_coords = []
    
    for i in range(total_elements):
        col = i % cells_per_side
        row = i // cells_per_side
        cx = col * cell_size
        cy = row * cell_size
        grid_coords.append((cx, cy))
        
        # Draw procedural graphics per slot
        if i == 0: # 9-Slice Panel Base
            margin = 32
            draw.rounded_rectangle([cx + margin, cy + margin, cx + cell_size - margin, cy + cell_size - margin], radius=32, fill=(255, 255, 255, 255))
        elif i == 1: # Joystick Base
            draw.ellipse([cx + 16, cy + 16, cx + cell_size - 16, cy + cell_size - 16], fill=(160, 165, 175, 255))
            draw.ellipse([cx + 48, cy + 48, cx + cell_size - 48, cy + cell_size - 48], fill=(110, 115, 125, 255))
        elif i == 2: # Joystick Tip
            draw.ellipse([cx + 32, cy + 32, cx + cell_size - 32, cy + cell_size - 32], fill=(210, 205, 195, 255))
            draw.ellipse([cx + 96, cy + 96, cx + cell_size - 96, cy + cell_size - 96], fill=(70, 75, 85, 255))
        elif i == 3: # Jump Icon
            draw.polygon([(cx + cell_size//2, cy + 32), (cx + cell_size - 48, cy + 128), (cx + cell_size//2 + 24, cy + 128), (cx + cell_size//2 + 24, cy + cell_size - 32), (cx + cell_size//2 - 24, cy + cell_size - 32), (cx + cell_size//2 - 24, cy + 128), (cx + 48, cy + 128)], fill=(245, 239, 230, 255))
        elif i == 4: # Use Icon
            draw.rounded_rectangle([cx + 80, cy + 64, cx + 176, cy + 208], radius=24, fill=(245, 239, 230, 255))
        elif i == 5: # Crouch Icon
            draw.polygon([(cx + cell_size//2, cy + cell_size - 32), (cx + cell_size - 48, cy + 128), (cx + cell_size//2 + 24, cy + 128), (cx + cell_size//2 + 24, cy + 32), (cx + cell_size//2 - 24, cy + 32), (cx + cell_size//2 - 24, cy + 128), (cx + 48, cy + 128)], fill=(245, 239, 230, 255))
        elif i == 6: # Hotbar Slot Box
            draw.rounded_rectangle([cx + 24, cy + 24, cx + cell_size - 24, cy + cell_size - 24], radius=20, fill=(40, 45, 55, 240), outline=(229, 193, 88, 255), width=6)
        elif i == 7: # Heart Icon
            draw.ellipse([cx + 48, cy + 64, cx + 128, cy + 144], fill=(235, 85, 85, 255))
            draw.ellipse([cx + 128, cy + 64, cx + 208, cy + 144], fill=(235, 85, 85, 255))
            draw.polygon([(cx + 64, cy + 112), (cx + cell_size - 64, cy + 112), (cx + cell_size//2, cy + 208)], fill=(235, 85, 85, 255))
        elif i == 8: # Hunger Icon
            draw.rounded_rectangle([cx + 64, cy + 96, cx + cell_size - 64, cy + 176], radius=20, fill=(215, 140, 60, 255))
        elif i == 9: # Water Icon
            draw.polygon([(cx + cell_size//2, cy + 32), (cx + cell_size - 64, cy + 160), (cx + cell_size//2, cy + 224), (cx + 64, cy + 160)], fill=(75, 150, 235, 255))
        elif i == 10: # Stamina Icon
            draw.polygon([(cx + 128, cy + 32), (cx + 64, cy + 144), (cx + 144, cy + 144), (cx + 96, cy + 224), (cx + 192, cy + 112), (cx + 128, cy + 112)], fill=(245, 205, 75, 255))
        elif i == 11: # Temperature Icon
            draw.ellipse([cx + 96, cy + 160, cx + 160, cy + 224], fill=(225, 75, 75, 255))
            draw.rectangle([cx + 112, cy + 64, cx + 144, cy + 176], fill=(225, 75, 75, 255))
        elif i == 12: # Meter Bar Background
            draw.rounded_rectangle([cx + 16, cy + 96, cx + cell_size - 16, cy + 160], radius=24, fill=(25, 28, 35, 255), outline=(60, 65, 75, 255), width=4)
        elif i == 13: # Neutral Slide Fill Track
            draw.rounded_rectangle([cx + 20, cy + 100, cx + cell_size - 20, cy + 156], radius=20, fill=(255, 255, 255, 255))

    # Save atlas image
    atlas.save(atlas_path_full)
    print(f"Master atlas successfully generated at: {atlas_path_full}")

    # Extract coordinates for mapping nodes accurately
    bx, by = grid_coords[1]   # Joystick Base
    tx, ty = grid_coords[2]   # Joystick Tip
    jx, jy = grid_coords[3]   # Jump Icon
    cx, cy = grid_coords[5]   # Crouch Icon
    hx, hy = grid_coords[6]   # Hotbar Slot
    cox, coy = grid_coords[7] # Heart Icon
    bx_track, by_track = grid_coords[12] # Bar Background Track
    bx_fill, by_fill = grid_coords[13]   # Neutral Slide Fill

    # 2. GENERATE GODOT SCENE (.tscn) WITH EXACT PRE-CALCULATED REGIONS
    tscn_content = f"""[gd_scene load_steps=2 format=3 uid="uid://ui_new_fully_automated"]

[ext_resource type="Texture2D" path="res://texture/ui_master_atlas.png" id="1_atlas"]

[node name="UI-new" type="Control"]
layout_mode = 3
anchors_preset = 15
anchor_right = 1.0
anchor_bottom = 1.0
grow_horizontal = 2
grow_vertical = 2

[node name="JoystickBase" type="TextureRect" parent="."]
custom_minimum_size = Vector2(200, 200)
layout_mode = 0
offset_left = 40.0
offset_top = 520.0
offset_right = 240.0
offset_bottom = 720.0
texture = ExtResource("1_atlas")
expand_mode = 1
stretch_mode = 5
region_enabled = true
region_rect = Rect2({bx}, {by}, {cell_size}, {cell_size})

[node name="JoystickTip" type="TextureRect" parent="JoystickBase"]
custom_minimum_size = Vector2(100, 100)
layout_mode = 1
anchors_preset = 8
anchor_left = 0.5
anchor_top = 0.5
anchor_right = 0.5
anchor_bottom = 0.5
offset_left = -50.0
offset_top = -50.0
offset_right = 50.0
offset_bottom = 50.0
grow_horizontal = 2
grow_vertical = 2
texture = ExtResource("1_atlas")
expand_mode = 1
stretch_mode = 5
region_enabled = true
region_rect = Rect2({tx}, {ty}, {cell_size}, {cell_size})

[node name="JumpButton" type="TextureRect" parent="."]
custom_minimum_size = Vector2(110, 110)
layout_mode = 0
offset_left = 1010.0
offset_top = 460.0
offset_right = 1120.0
offset_bottom = 570.0
texture = ExtResource("1_atlas")
expand_mode = 1
stretch_mode = 5
region_enabled = true
region_rect = Rect2({jx}, {jy}, {cell_size}, {cell_size})

[node name="CrouchButton" type="TextureRect" parent="."]
custom_minimum_size = Vector2(110, 110)
layout_mode = 0
offset_left = 1010.0
offset_top = 590.0
offset_right = 1120.0
offset_bottom = 700.0
texture = ExtResource("1_atlas")
expand_mode = 1
stretch_mode = 5
region_enabled = true
region_rect = Rect2({cx}, {cy}, {cell_size}, {cell_size})

[node name="HotbarContainer" type="HBoxContainer" parent="."]
layout_mode = 1
anchors_preset = 7
anchor_left = 0.5
anchor_top = 1.0
anchor_right = 0.5
anchor_bottom = 1.0
offset_left = -200.0
offset_top = -100.0
offset_right = 200.0
offset_bottom = -15.0
grow_horizontal = 2
grow_vertical = 0
theme_override_constants/separation = 12

[node name="Slot1" type="TextureRect" parent="HotbarContainer"]
custom_minimum_size = Vector2(80, 80)
layout_mode = 2
texture = ExtResource("1_atlas")
expand_mode = 1
stretch_mode = 5
region_enabled = true
region_rect = Rect2({hx}, {hy}, {cell_size}, {cell_size})

[node name="Slot2" type="TextureRect" parent="HotbarContainer"]
custom_minimum_size = Vector2(80, 80)
layout_mode = 2
texture = ExtResource("1_atlas")
expand_mode = 1
stretch_mode = 5
region_enabled = true
region_rect = Rect2({hx}, {hy}, {cell_size}, {cell_size})

[node name="Slot3" type="TextureRect" parent="HotbarContainer"]
custom_minimum_size = Vector2(80, 80)
layout_mode = 2
texture = ExtResource("1_atlas")
expand_mode = 1
stretch_mode = 5
region_enabled = true
region_rect = Rect2({hx}, {hy}, {cell_size}, {cell_size})

[node name="Slot4" type="TextureRect" parent="HotbarContainer"]
custom_minimum_size = Vector2(80, 80)
layout_mode = 2
texture = ExtResource("1_atlas")
expand_mode = 1
stretch_mode = 5
region_enabled = true
region_rect = Rect2({hx}, {hy}, {cell_size}, {cell_size})

[node name="StatusContainer" type="VBoxContainer" parent="."]
layout_mode = 0
offset_left = 400.0
offset_top = 660.0
offset_right = 720.0
offset_bottom = 740.0
theme_override_constants/separation = 10

[node name="HealthBar" type="Control" parent="StatusContainer"]
custom_minimum_size = Vector2(320, 26)
layout_mode = 2

[node name="HeartIcon" type="TextureRect" parent="StatusContainer/HealthBar"]
custom_minimum_size = Vector2(32, 32)
layout_mode = 0
offset_left = -40.0
offset_top = -3.0
offset_right = -8.0
offset_bottom = 29.0
texture = ExtResource("1_atlas")
expand_mode = 1
stretch_mode = 5
region_enabled = true
region_rect = Rect2({cox}, {coy}, {cell_size}, {cell_size})

[node name="BarTrack" type="TextureRect" parent="StatusContainer/HealthBar"]
layout_mode = 1
anchors_preset = 15
anchor_right = 1.0
anchor_bottom = 1.0
grow_horizontal = 2
grow_vertical = 2
texture = ExtResource("1_atlas")
expand_mode = 1
stretch_mode = 0
region_enabled = true
region_rect = Rect2({bx_track}, {by_track}, {cell_size}, {cell_size})

[node name="BarFill" type="TextureRect" parent="StatusContainer/HealthBar"]
modulate = Color(0.9, 0.2, 0.2, 1)
layout_mode = 0
offset_left = 4.0
offset_top = 4.0
offset_right = 220.0
offset_bottom = 22.0
texture = ExtResource("1_atlas")
expand_mode = 1
stretch_mode = 0
region_enabled = true
region_rect = Rect2({bx_fill}, {by_fill}, {cell_size}, {cell_size})
"""

    with open(scene_path, "w", encoding="utf-8") as f:
        f.write(tscn_content)
        
    print(f"Successfully generated clean UI scene at: {scene_path}")

if __name__ == "__main__":
    build_master_ui_system()
