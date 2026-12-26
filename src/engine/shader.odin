package engine

import "core:strings"

ShaderValue :: union {
	f32,
	i32,
	[2]f32,
	[3]f32,
	[4]f32,
}

load_shader :: proc(path: string) -> int {
	if handle, ok := engine_game_state.asset_cache.shader_cache[path]; ok do return handle

	cpath := strings.clone_to_cstring(path, context.temp_allocator)
	size := engine_game_state.platform.get_file_size(cpath)
	if size <= 0 do return 0
	buf := make([]u8, size, context.temp_allocator)
	if !engine_game_state.platform.load_file(cpath, raw_data(buf), size) do return -1

	src := cstring(&buf[0])
	handle := engine_game_state.platform.create_fragment_shader(&src)
	if handle != 0 do engine_game_state.asset_cache.shader_cache[strings.clone(path)] = handle
	return handle
}
