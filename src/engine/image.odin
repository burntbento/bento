package engine

import "core:mem"
import "vendor:stb/image"

Image :: struct {
	x, y:          int,
	width, height: int,
	channels:      int, // channels normally 4 for r g b a
	bpp:           int, // bytes per pixel
	data:          ^u32, // the actual pixel data
	ok:            bool,
	allocator:     mem.Allocator,
}

destroy_image :: proc(image: ^Image) {
	allocator := image.allocator
	free(image.data, allocator)
	free(image, allocator)
}

load_image :: proc(
	path: cstring,
	allocator := context.temp_allocator,
	loc := #caller_location,
) -> (
	Image,
	Error,
) {

	img: Image

	size := engine_game_state.platform.get_file_size(path)
	assert(size > 0)

	buffer := make([]u8, size, allocator)
	engine_game_state.platform.load_file(path, raw_data(buffer), size)

	width, height, channels: i32
	decoded := image.load_from_memory(
		raw_data(buffer),
		cast(i32)size,
		&width,
		&height,
		&channels,
		4,
	)
	if (decoded == nil) {
		return img, IO_ERROR{message = "Failed to decode file", location = loc}
	}
	defer image.image_free(decoded)

	data_size := int(width) * int(height) * 4
	data := make([]u8, data_size, allocator)
	mem.copy(raw_data(data), decoded, data_size)

	img.width = int(width)
	img.height = int(height)

	img.channels = int(channels)
	img.bpp = 4
	img.data = cast(^u32)raw_data(data)
	img.ok = true
	img.allocator = allocator
	return img, nil
}

screenshot :: proc(x, y, width, height: int, allocator := context.allocator) -> ^Image {
	bpp :: 4
	image := new(Image, allocator)
	image.allocator = allocator
	image.bpp = bpp
	image.channels = 4
	image.width = width
	image.height = height
	image.x = x
	image.y = y

	data := engine_game_state.platform.screenshot(
		image.x,
		image.y,
		image.width,
		image.height,
		image.bpp,
		allocator,
	)

	image.data = cast(^u32)raw_data(data)
	image.ok = true
	return image
}

save_image :: proc(image: ^Image, path: string) -> bool {
	return engine_game_state.platform.save_image(image, path)
}
