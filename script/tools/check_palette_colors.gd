@tool
extends SceneTree

func _init():
    var img := Image.new()
    var err := img.load("res://texture/models_color-pallete-real.png")
    if err != OK:
        print("Failed to load palette")
        quit(1)
        return
    
    print("Palette size: ", img.get_size(), " format: ", img.get_format())
    
    var regions = {
        "PLANK_WIDE": Vector2(108.0 / 256.0, 16.0 / 128.0),
        "PLANK_PORCH": Vector2(124.0 / 256.0, 16.0 / 128.0),
        "WOOD_POST": Vector2(148.0 / 256.0, 16.0 / 128.0),
        "WOOD_DARK": Vector2(156.0 / 256.0, 16.0 / 128.0),
        "STONE_BRACE": Vector2(168.0 / 256.0, 16.0 / 128.0),
        "ROOF_WOOD": Vector2(132.0 / 256.0, 16.0 / 128.0),
        "IRON_FIXTURE": Vector2(60.0 / 256.0, 100.0 / 128.0),
        "GLASS_TINT": Vector2(212.0 / 256.0, 16.0 / 128.0),
        "CHALK_WHITE": Vector2(232.0 / 256.0, 16.0 / 128.0)
    }
    
    var w := img.get_width()
    var h := img.get_height()
    for name in regions:
        var uv: Vector2 = regions[name]
        var px = clampi(int(uv.x * float(w)), 0, w - 1)
        var py = clampi(int(uv.y * float(h)), 0, h - 1)
        var col := img.get_pixel(px, py)
        print("%s at (%d, %d) -> #%s (%s)" % [name, px, py, col.to_html(false), col])
    quit(0)
