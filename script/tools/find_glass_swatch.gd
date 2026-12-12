@tool
extends SceneTree

func _init():
    var img := Image.new()
    img.load("res://texture/models_color-pallete-real.png")
    var w := img.get_width()
    var h := img.get_height()
    print("Searching for blue / cyan / glass pixels in palette...")
    for y in range(0, h, 4):
        for x in range(0, w, 4):
            var c := img.get_pixel(x, y)
            if c.b > c.r * 1.2 and c.b > 0.3:
                print("Glass/Blue candidate at (%d, %d): #%s %s" % [x, y, c.to_html(false), c])
            elif c.r > 0.6 and c.g > 0.6 and c.b > 0.6:
                print("Light neutral candidate at (%d, %d): #%s %s" % [x, y, c.to_html(false), c])
    quit(0)
