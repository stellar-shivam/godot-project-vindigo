@tool
extends SceneTree

func _init() -> void:
	print("--- Baking Packed Normal + Height Maps for True 3D Mobile ---")
	_bake_terrain_normal_height()
	_bake_models_normal_height()
	print("--- Baking Complete! ---")
	quit()

func _sobel_normal_and_ao(h_img: Image, strength: float = 4.2) -> Image:
	var w := h_img.get_width()
	var h := h_img.get_height()
	var out := Image.create(w, h, false, Image.FORMAT_RGBA8)
	
	for y in range(h):
		var y_prev := (y - 1 + h) % h
		var y_next := (y + 1) % h
		for x in range(w):
			var x_prev := (x - 1 + w) % w
			var x_next := (x + 1) % w
			
			var tl := h_img.get_pixel(x_prev, y_prev).r
			var tc := h_img.get_pixel(x, y_prev).r
			var tr := h_img.get_pixel(x_next, y_prev).r
			var ml := h_img.get_pixel(x_prev, y).r
			var mc := h_img.get_pixel(x, y).r
			var mr := h_img.get_pixel(x_next, y).r
			var bl := h_img.get_pixel(x_prev, y_next).r
			var bc := h_img.get_pixel(x, y_next).r
			var br := h_img.get_pixel(x_next, y_next).r
			
			# Sobel gradients
			var dx := (tr + 2.0 * mr + br) - (tl + 2.0 * ml + bl)
			var dy := (bl + 2.0 * bc + br) - (tl + 2.0 * tc + tr)
			
			var normal := Vector3(-dx * strength, -dy * strength, 1.0).normalized()
			
			# Cavity / Crevice AO: balanced floor to prevent pitch black crevice artifacts
			var laplacian := (tc + bc + ml + mr) * 0.25 - mc
			var cavity := clampf(mc * 0.45 + 0.55 - laplacian * 2.0, 0.35, 1.0)
			
			# Pack: R=Nx, G=Ny, B=Cavity AO, A=Height
			var nr := normal.x * 0.5 + 0.5
			var ng := normal.y * 0.5 + 0.5
			out.set_pixel(x, y, Color(nr, ng, cavity, mc))
			
	return out

func _bake_terrain_normal_height() -> void:
	var sz := 256
	var h_img := Image.create(sz, sz, false, Image.FORMAT_RF)
	
	var n_pebble := FastNoiseLite.new()
	n_pebble.noise_type = FastNoiseLite.TYPE_CELLULAR
	n_pebble.cellular_return_type = FastNoiseLite.RETURN_CELL_VALUE
	n_pebble.cellular_distance_function = FastNoiseLite.DISTANCE_MANHATTAN
	n_pebble.frequency = 0.038 * 2.0
	
	var n_gravel := FastNoiseLite.new()
	n_gravel.noise_type = FastNoiseLite.TYPE_CELLULAR
	n_gravel.cellular_return_type = FastNoiseLite.RETURN_DISTANCE
	n_gravel.frequency = 0.09 * 2.0
	
	var n_ruts := FastNoiseLite.new()
	n_ruts.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n_ruts.frequency = 0.016 * 2.0
	
	var n_dirt := FastNoiseLite.new()
	n_dirt.noise_type = FastNoiseLite.TYPE_PERLIN
	n_dirt.frequency = 0.06 * 2.0
	
	for y in range(sz):
		for x in range(sz):
			var fx := float(x)
			var fy := float(y)
			# Cobblestone & pebbles
			var p := (n_pebble.get_noise_2d(fx, fy) * 0.5 + 0.5)
			var g := (n_gravel.get_noise_2d(fx, fy) * 0.5 + 0.5)
			var d := (n_dirt.get_noise_2d(fx, fy) * 0.5 + 0.5)
			var r := (n_ruts.get_noise_2d(fx * 0.5, fy * 2.2) * 0.5 + 0.5)
			
			var height := p * 0.38 + (1.0 - g) * 0.32 + d * 0.18 + r * 0.12
			h_img.set_pixel(x, y, Color(height, height, height, 1.0))
			
	var packed := _sobel_normal_and_ao(h_img, 4.6)
	packed.save_png("res://texture/terrain_normal_height.png")
	print("Saved res://texture/terrain_normal_height.png (256x256)")

func _bake_models_normal_height() -> void:
	# 512x512 Atlas (4 Quadrants of 256x256):
	# Top-Left (0..256, 0..256): Tree Bark (deep vertical sculpted fissures & tactile ridges)
	# Top-Right (256..512, 0..256): Rock & Stone (craggy granite fissures & angular fractures)
	# Bottom-Left (0..256, 256..512): Foliage (leaf venation, cellular lobes & pine needles)
	# Bottom-Right (256..512, 256..512): Timber Planks (fine linear wood grain & knot whorls)
	var w := 512
	var h := 512
	var h_img := Image.create(w, h, false, Image.FORMAT_RF)
	
	# Bark noise: chunky vertical fissures (tuned for 12-16 deep furrows around trunk)
	var n_bark_groove := FastNoiseLite.new()
	n_bark_groove.noise_type = FastNoiseLite.TYPE_CELLULAR
	n_bark_groove.cellular_return_type = FastNoiseLite.RETURN_DISTANCE
	n_bark_groove.frequency = 0.016
	
	var n_bark_fiber := FastNoiseLite.new()
	n_bark_fiber.noise_type = FastNoiseLite.TYPE_PERLIN
	n_bark_fiber.frequency = 0.035
	
	# Rock noise: Voronoi angular crags + cleavage planes
	var n_rock_facet := FastNoiseLite.new()
	n_rock_facet.noise_type = FastNoiseLite.TYPE_CELLULAR
	n_rock_facet.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_DIV
	n_rock_facet.frequency = 0.018
	
	var n_rock_grain := FastNoiseLite.new()
	n_rock_grain.noise_type = FastNoiseLite.TYPE_PERLIN
	n_rock_grain.frequency = 0.07
	
	# Foliage noise: cellular leaf venation + needle clusters
	var n_leaf_cell := FastNoiseLite.new()
	n_leaf_cell.noise_type = FastNoiseLite.TYPE_CELLULAR
	n_leaf_cell.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB
	n_leaf_cell.frequency = 0.038
	
	var n_leaf_micro := FastNoiseLite.new()
	n_leaf_micro.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n_leaf_micro.frequency = 0.085
	
	# Timber plank noise: linear wood grain + subtle knot whorls
	var n_plank_grain := FastNoiseLite.new()
	n_plank_grain.noise_type = FastNoiseLite.TYPE_PERLIN
	n_plank_grain.frequency = 0.028
	
	var n_plank_knots := FastNoiseLite.new()
	n_plank_knots.noise_type = FastNoiseLite.TYPE_CELLULAR
	n_plank_knots.cellular_return_type = FastNoiseLite.RETURN_CELL_VALUE
	n_plank_knots.frequency = 0.012
	
	for y in range(h):
		for x in range(w):
			var fx := float(x)
			var fy := float(y)
			var height := 0.5
			if y < 256:
				if x < 256:
					# Quadrant (0,0): Tree Bark (vertical ridges)
					var bg := n_bark_groove.get_noise_2d(fx * 3.2, fy * 0.44)
					var bf := n_bark_fiber.get_noise_2d(fx * 7.0, fy * 0.90)
					var ridge := 1.0 - absf(bg)
					ridge = ridge * ridge * (3.0 - 2.0 * ridge)
					height = clampf(ridge * 0.72 + (bf * 0.5 + 0.5) * 0.28, 0.0, 1.0)
				else:
					# Quadrant (1,0): Rock & Stone (crags & facets)
					var rx := (fx - 256.0) * 2.0
					var ry := fy * 2.0
					var rf := n_rock_facet.get_noise_2d(rx, ry)
					var rg := n_rock_grain.get_noise_2d(rx, ry)
					var crag := clampf((rf - 0.22) * 2.0, 0.0, 1.0)
					height = clampf(crag * 0.72 + (rg * 0.5 + 0.5) * 0.28, 0.0, 1.0)
			else:
				if x < 256:
					# Quadrant (0,1): Foliage Leaves & Pine Needles
					var lx := fx * 2.0
					var ly := (fy - 256.0) * 2.0
					var lc := n_leaf_cell.get_noise_2d(lx, ly)
					var lm := n_leaf_micro.get_noise_2d(lx * 1.8, ly * 1.8)
					var leaf := clampf(absf(lc) * 0.65 + (lm * 0.5 + 0.5) * 0.35, 0.0, 1.0)
					height = leaf
				else:
					# Quadrant (1,1): Timber Planks & Grain
					var tx := (fx - 256.0) * 2.0
					var ty := (fy - 256.0) * 2.0
					var pg := n_plank_grain.get_noise_2d(tx * 0.22, ty * 1.6)
					var pk := n_plank_knots.get_noise_2d(tx * 0.05, ty * 0.12)
					var plank := clampf((pg * 0.72 + pk * 0.28) * 0.5 + 0.5, 0.0, 1.0)
					height = plank
				
			h_img.set_pixel(x, y, Color(height, height, height, 1.0))
			
	var packed := _sobel_normal_and_ao(h_img, 4.2)
	packed.save_png("res://texture/models_normal_height.png")
	print("Saved res://texture/models_normal_height.png (512x512, 4 quadrants)")
