class_name PsxTex
## Tiny procedural PSX-style textures: very low resolution + NEAREST sampling
## so the liquid and foam read as chunky dithered pixels (GDD PSX look). The
## images are near-white, so the material's albedo_color still drives the hue
## (wort -> beer, cream foam); the texture only adds pixel detail + bubbles.


## Fine-grain PSX liquid: the old 16 px sheet read as huge blocks, so the base
## size is 32 now (smaller pixels) with more, finer bubbles.
static func liquid(seed: int, size: int = 32, contrast: float = 0.14, bubbles: int = 12) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var lo := 1.0 - contrast
	for y in size:
		for x in size:
			var v := rng.randf_range(lo, 1.0)
			img.set_pixel(x, y, Color(v, v, v, 1.0))
	for i in bubbles:
		var bx := rng.randi_range(1, size - 2)
		var by := rng.randi_range(1, size - 2)
		img.set_pixel(bx, by, Color(1.0, 1.0, 1.0, 1.0))
		if bx + 1 < size:
			img.set_pixel(bx + 1, by, Color(0.95, 0.95, 0.95, 1.0))
	return ImageTexture.create_from_image(img)


## Foam sheet: a near-white field punctuated by small round bubble-shadow pits,
## so the cap reads as a head of foam rather than flat paint once NEAREST-scaled.
static func foam(seed: int, size: int = 32, holes: int = 26) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	for y in size:
		for x in size:
			var v := rng.randf_range(0.86, 1.0)
			img.set_pixel(x, y, Color(v, v, v * 0.97, 1.0))
	for i in holes:
		var cx := rng.randi_range(2, size - 3)
		var cy := rng.randi_range(2, size - 3)
		var rr := rng.randi_range(1, 2)
		for dy in range(-rr, rr + 1):
			for dx in range(-rr, rr + 1):
				if dx * dx + dy * dy > rr * rr:
					continue
				var px: int = cx + dx
				var py: int = cy + dy
				if px < 0 or px >= size or py < 0 or py >= size:
					continue
				var s := 0.64 + rng.randf_range(0.0, 0.12)
				img.set_pixel(px, py, Color(s, s, s * 0.96, 1.0))
	return ImageTexture.create_from_image(img)


## Build a flat unshaded material tinted by `tint`, sampling `tex` pixelated.
static func psx_material(tex: Texture2D, tint: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = tint
	mat.albedo_texture = tex
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return mat
