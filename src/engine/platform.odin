package engine

WindowFlags :: distinct bit_set[WindowFlag]

// not all have been added
WindowFlag :: enum {
	FULLSCREEN          = 0,
	OPENGL              = 1, // has to be on
	OCCLUDED            = 2,
	HIDDEN              = 3,
	BORDERLESS          = 4,
	RESIZABLE           = 5,
	MINIMIZED           = 6,
	MAXIMIZED           = 7,
	MOUSE_GRABBED       = 8,
	INPUT_FOCUS         = 9,
	MOUSE_FOCUS         = 10,
	EXTERNAL            = 11,
	MODAL               = 12,
	HIGH_PIXEL_DENSITY  = 13,
	MOUSE_CAPTURE       = 14,
	MOUSE_RELATIVE_MODE = 15,
	ALWAYS_ON_TOP       = 16,
	UTILITY             = 17,
	TOOLTIP             = 18,
	POPUP_MENU          = 19,
	KEYBOARD_GRABBED    = 20,
	FILL_DOCUMENT       = 21,
	NOT_FOCUSABLE       = 31,
}

ScaleMode :: enum {
	NEAREST,
	LINEAR,
	PIXELART,
}

BlendMode :: enum {
	ALPHA,
	MULTIPLY,
	ADD,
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
	window_flags:  WindowFlags,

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
	get_file_size:                proc(path: cstring) -> int,
	load_file:                    proc(path: cstring, buffer: rawptr, size: int) -> bool,
	write_file:                   proc(
		path: string,
		buffer: rawptr,
		size: int,
		storage: Storage,
	) -> bool,

	// graphics
	create_texture:               proc(width, height, channels, bpp: int, data: ^u32) -> int,
	destroy_all_textures:         proc(),
	get_window_size:              proc() -> (int, int),
	get_window_density:           proc() -> f32,
	get_window_size_pixels:       proc() -> (int, int),
	get_window_position:          proc() -> (int, int),
	set_window_position:          proc(x: int, y: int),
	set_window_hit_test:          proc(titlebar_height: int),
	minimize_window:              proc(),
	create_canvas:                proc() -> int,
	get_canvas_info:              proc(canvas_handle: int) -> CanvasInfo,
	get_canvas_dimensions:        proc(canvas_handle: int) -> (width: int, height: int),
	set_swap_interval:            proc(swap_interval: SwapInterval),
	set_window_icon_from_path:    proc(path: string),
	set_window_icon_from_texture: proc(texture_handle: int, src: Rect, color: Color),
	screenshot:                   proc(
		x, y, width, height, bpp: int,
		allocator := context.allocator,
	) -> []u8,
	save_image:                   proc(image: ^Image, path: string) -> bool,
	create_fragment_shader:       proc(shader_source: ^cstring) -> int,

	// audio
	is_sound_playing:             proc(handle: int) -> bool,
	pause_sound:                  proc(handle: int) -> bool,
	resume_sound:                 proc(handle: int) -> bool,
	set_sound_volume:             proc(handle: int, volume: f64) -> bool,
	play_sound:                   proc(
		format, channels, freq: int,
		data: ^u8,
		length: int,
		volume: f64,
	) -> int,
	destroy_all_sounds:           proc(),
	load_sound:                   proc(
		data: ^u8,
		length: int,
		format, channels, freq: ^int,
		out_buffer: ^[^]u8,
		out_length: ^u32,
	) -> bool,

	// cursors
	create_cursor:                proc(
		texture_handle: int,
		src: Rect,
		hot_x: int,
		hot_y: int,
		scale_mode := ScaleMode.LINEAR,
	) -> int,
	create_animated_cursor:       proc(
		texture_handle: int,
		start_frame: Rect,
		frames: int,
		duration: int,
		hot_x: int,
		hot_y: int,
	) -> int,
	set_cursor:                   proc(cursor_handle: int),

	// fonts
	destroy_all_fonts:            proc(),
	load_font_from_path:          proc(path: string, size: f32) -> int,
	load_font_from_mem:           proc(data: []u8, size: f32) -> int,
	measure_text:                 proc(
		font_handle: int,
		text: string,
	) -> (
		width: int,
		height: int,
	),

	// text input
	start_text_input:             proc(),
	stop_text_input:              proc(),
	get_text_input_buffer:        proc() -> ([64]u8, int),

	// gamepad
	gamepad_rumble:               proc(
		low_frequency_rumble: u16,
		high_frequency_rumble: u16,
		duration_ms: u32,
	),
	set_deadzone:                 proc(dz: f64),
	get_deadzone:                 proc() -> f64,

	// logger
	logger:                       proc(level: LoggerLevels, msg: string, args: ..any),

	// memory
	free_mem:                     proc(mem: rawptr),
}
