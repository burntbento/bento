package engine

ScaleMode :: enum {
	NEAREST,
	LINEAR,
	PIXELART,
}

SwapInterval :: enum {
	ADAPTIVE_SYNC,
	IMMEDIATE,
	VSYNC,
}

// PlatformConfig is used to set settings of platform layer
PlatformConfig :: struct {
	title:         string,
	window_width:  int,
	window_height: int,
	fullscreen:    bool,

	// scale mode
	scale_mode:    ScaleMode,

	// swap interval
	swap_interval: SwapInterval,

	// storage
	org:           string,
	app:           string,

	// logging
	logging_level: LoggerLevels,
}

// Platform is a v table that is filled in the execute logic
Platform :: struct {
	// files
	get_file_size:          proc(path: cstring) -> int,
	load_file:              proc(path: cstring, buffer: rawptr, size: int) -> bool,
	write_file:             proc(
		path: string,
		buffer: rawptr,
		size: int,
		storage: Storage,
	) -> bool,

	// graphics
	create_texture:         proc(width, height, channels, bpp: int, data: ^u32) -> int,
	destroy_all_textures:   proc(),
	get_window_size:        proc() -> (int, int),
	get_window_density:     proc() -> f32,
	get_window_size_pixels: proc() -> (int, int),
	create_canvas:          proc() -> int,
	get_canvas_info:        proc(canvas_handle: int) -> CanvasInfo,
	get_canvas_dimensions:  proc(canvas_handle: int) -> (width: int, height: int),
	set_swap_interval:      proc(swap_interval: SwapInterval),
	set_window_icon:        proc(path: string),

	// audio
	is_sound_playing:       proc(handle: int) -> bool,
	pause_sound:            proc(handle: int) -> bool,
	resume_sound:           proc(handle: int) -> bool,
	set_sound_volume:       proc(handle: int, volume: f64) -> bool,
	play_sound:             proc(
		format, channels, freq: int,
		data: ^u8,
		length: int,
		volume: f64,
	) -> int,
	destroy_all_sounds:     proc(),
	load_sound:             proc(
		data: ^u8,
		length: int,
		format, channels, freq: ^int,
		out_buffer: ^[^]u8,
		out_length: ^u32,
	) -> bool,

	// cursors
	create_cursor:          proc(
		texture_handle: int,
		src: Rect,
		hot_x: int,
		hot_y: int,
		scale_mode := ScaleMode.LINEAR,
	) -> int,
	create_animated_cursor: proc(
		texture_handle: int,
		start_frame: Rect,
		frames: int,
		duration: int,
		hot_x: int,
		hot_y: int,
	) -> int,
	set_cursor:             proc(cursor_handle: int),

	// fonts
	destroy_all_fonts:      proc(),
	load_font_from_path:    proc(path: string, size: f32) -> int,
	load_font_from_mem:     proc(data: []u8, size: f32) -> int,
	measure_text:           proc(font_handle: int, text: string) -> (width: int, height: int),

	// text input
	start_text_input:       proc(),
	stop_text_input:        proc(),
	get_text_input_buffer:  proc() -> ([64]u8, int),

	// gamepad
	gamepad_rumble:         proc(
		low_frequency_rumble: u16,
		high_frequency_rumble: u16,
		duration_ms: u32,
	),
	set_deadzone:           proc(dz: f64),
	get_deadzone:           proc() -> f64,

	// logger
	logger:                 proc(level: LoggerLevels, msg: string, args: ..any),

	// memory
	free_mem:               proc(mem: rawptr),
}
