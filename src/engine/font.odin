package engine

import "core:fmt"

@(private)
font_make_key :: proc(path: string, size: f32) -> string {
	return fmt.aprintf("%s-%d", path, int(size), context.allocator)
}

// only ttf fonts
load_font :: proc(path: string, size: f32) -> int {
	key := font_make_key(path, size)
	if handle, ok := engine_game_state.asset_cache.font_cache[key]; ok {
		delete(key)
		return handle
	}
	font := engine_game_state.platform.load_font_from_path(path, size)
	engine_game_state.asset_cache.font_cache[key] = font
	return font
}
