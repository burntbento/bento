package engine

import "core:mem"

/*
	 NOTE: custom commands in clay must have something in them so that clay doesnt think its nil.
	 Very annoying to debug when you think everything should be working.
*/

// custom commands for clay renderer
ClayNineSliceFrame :: struct {
	texture:   int,
	origin:    Vector2,
	tile_size: int,
	scale:     int,
}


ClayCustomTag :: enum {
	NINESLICE,
	CANVAS,
}

// add custom commands to the tagged union
ClayCustom :: struct {
	tag:  ClayCustomTag,
	data: rawptr,
}


// create a new nine slice struct
clay_new_nine_slice_frame :: proc(
	origin: Vector2,
	texture: int,
	scale: int,
	tile_size: int,
	arena_allocator: mem.Allocator,
) -> ^ClayNineSliceFrame {
	data := new(ClayNineSliceFrame, arena_allocator)
	data.texture = texture
	data.scale = scale
	data.tile_size = tile_size
	data.origin = origin
	return data
}
