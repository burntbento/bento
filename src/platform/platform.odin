package platform_opengl

import "bento:engine"
import "core:c"
import "core:fmt"
import "core:math"
import "core:math/linalg/glsl"
import "core:mem"
import "core:strings"
import gl "vendor:OpenGL"
import sdl "vendor:sdl3"
import sdl_image "vendor:sdl3/image"
import ttf "vendor:sdl3/ttf"


// NOTE: Should I use a arena for any allocations that live for the lifetime of the game?

PlatformStorage :: struct {
	title:    ^sdl.Storage,
	writable: ^sdl.Storage,
}

/*
   Globals

   All global variables for platform layer should live in this block with a short description of what it is.
*/


// -- OPENGL Version -- //
MAJOR :: 4
MINOR :: 6

gl_context: sdl.GLContext

window: ^sdl.Window // sdl window
window_width, window_height: int // window width and height, it should adjust on resize
screen_width, screen_height: int // the screen width and height, this will differ on a hdpi display
window_density: f32

renderer: ^Renderer // opengl renderer

platform_config: ^PlatformConfig // config

gamepad: ^sdl.Gamepad // for gamepad
platform_storage: ^PlatformStorage // sdl platform_storage interface
audio_device: sdl.AudioDeviceID // sdl audio device
render_cam: ^engine.Camera2D // sdl renderer
default_canvas: int // frame buffer to swap


text_buffer: [64]u8 // text buffer for text input not key input
text_buffer_len: int // text buffer length

MAX_CONCURRENT_AUDIO_STREAMS :: 32
PLACEHOLDER_TEXTURE_HANDLE :: -1

placeholder_texture: RendererTexture // pointer for placeholder texture
textures: [dynamic]RendererTexture // dynamic array of textures
streams: [MAX_CONCURRENT_AUDIO_STREAMS]^sdl.AudioStream // array of audio streams
stream_count := 0 // current stream count, could also migrate to dynamic array

// fonts
debug_font_data := #load("../../assets/fonts/1980v23P01.ttf")
debug_font_handle: int
debug_font_size :: 16

fonts: [dynamic]FontAtlas // dynamic array of ttf fonts
text_engine: ^ttf.TextEngine // pointer to sdl text engine

DEADZONE: f64

NUM_CIRCLE_SEGMENTS :: 48


@(private)
PlatformConfig :: struct {
	title:         cstring,
	window_width:  c.int,
	window_height: c.int,
	flags:         sdl.WindowFlags,
	swap_interval: engine.SwapInterval,
	org:           cstring, // for storage api
	app:           cstring, // for storage api
	scale_mode:    i32,
	logging_level: engine.LoggerLevels,
	// allocator
	_allocator:    mem.Allocator,
}

@(private)
platform_config_new :: proc(
	config: engine.PlatformConfig,
	allocator := context.allocator,
) -> ^PlatformConfig {

	p_config := new(PlatformConfig, allocator)

	title, err := strings.clone_to_cstring(config.title, allocator)
	if err != nil {
		panic("Failed to load config, cstring clone allocation failed")
	}

	org, org_err := strings.clone_to_cstring(config.org, allocator)
	if org_err != nil {
		panic("Failed to load config, cstring clone allocation failed")
	}

	app, app_err := strings.clone_to_cstring(config.app, allocator)
	if app_err != nil {
		panic("Failed to load config, cstring clone allocation failed")
	}

	flags: sdl.WindowFlags = {.HIGH_PIXEL_DENSITY, .OPENGL}

	if .FULLSCREEN in config.window_flags do flags += {.FULLSCREEN}
	if .BORDERLESS in config.window_flags do flags += {.BORDERLESS}
	if .OCCLUDED in config.window_flags do flags += {.OCCLUDED}
	if .HIDDEN in config.window_flags do flags += {.HIDDEN}
	if .RESIZABLE in config.window_flags do flags += {.RESIZABLE}
	if .MINIMIZED in config.window_flags do flags += {.MINIMIZED}
	if .MAXIMIZED in config.window_flags do flags += {.MAXIMIZED}
	if .MOUSE_GRABBED in config.window_flags do flags += {.MOUSE_GRABBED}
	if .INPUT_FOCUS in config.window_flags do flags += {.INPUT_FOCUS}
	if .MOUSE_FOCUS in config.window_flags do flags += {.MOUSE_FOCUS}
	if .EXTERNAL in config.window_flags do flags += {.EXTERNAL}
	if .MODAL in config.window_flags do flags += {.MODAL}
	if .HIGH_PIXEL_DENSITY in config.window_flags do flags += {.HIGH_PIXEL_DENSITY}
	if .MOUSE_CAPTURE in config.window_flags do flags += {.MOUSE_CAPTURE}
	if .MOUSE_RELATIVE_MODE in config.window_flags do flags += {.MOUSE_RELATIVE_MODE}
	if .ALWAYS_ON_TOP in config.window_flags do flags += {.ALWAYS_ON_TOP}
	if .UTILITY in config.window_flags do flags += {.UTILITY}
	if .TOOLTIP in config.window_flags do flags += {.TOOLTIP}
	if .POPUP_MENU in config.window_flags do flags += {.POPUP_MENU}
	if .KEYBOARD_GRABBED in config.window_flags do flags += {.KEYBOARD_GRABBED}
	if .FILL_DOCUMENT in config.window_flags do flags += {.FILL_DOCUMENT}
	if .NOT_FOCUSABLE in config.window_flags do flags += {.NOT_FOCUSABLE}

	p_config.title = title

	// window
	p_config.window_width = c.int(config.window_width)
	p_config.window_height = c.int(config.window_height)

	// storage
	p_config.org = org
	p_config.app = app

	// sdl flags
	p_config.flags = flags

	// logging level
	p_config.logging_level = config.logging_level

	// set scale mode
	switch config.scale_mode {
	case .LINEAR:
		p_config.scale_mode = gl.LINEAR
	case .NEAREST:
		p_config.scale_mode = gl.NEAREST
	case .PIXELART:
		p_config.scale_mode = gl.NEAREST
	case:
		p_config.scale_mode = gl.LINEAR

	}

	p_config.swap_interval = config.swap_interval


	// set allocator
	p_config._allocator = allocator

	return p_config
}

platform_config_destroy :: proc(platform_config: ^PlatformConfig) {
	allocator := platform_config._allocator
	delete(platform_config.title)
	delete(platform_config.org)
	delete(platform_config.app)
	free(platform_config, allocator)
}


init :: proc(config: engine.PlatformConfig) {
	// parse config
	platform_config = platform_config_new(config)

	init_logger(platform_config.logging_level)

	if (!sdl.Init(sdl.INIT_VIDEO | sdl.INIT_AUDIO | sdl.INIT_GAMEPAD)) {
		logger(.ERROR, "SDL could not be initialised: %s", sdl.GetError())
		panic("initialisation error: failed to initialise SDL")
	}

	// set window hints
	sdl.GL_SetAttribute(sdl.GL_CONTEXT_MAJOR_VERSION, MAJOR)
	sdl.GL_SetAttribute(sdl.GL_CONTEXT_MINOR_VERSION, MINOR)
	sdl.GL_SetAttribute(sdl.GL_CONTEXT_PROFILE_MASK, i32(sdl.GL_CONTEXT_PROFILE_CORE))
	sdl.GL_SetAttribute(sdl.GL_DOUBLEBUFFER, 1)

	window = sdl.CreateWindow(
		platform_config.title,
		platform_config.window_width,
		platform_config.window_height,
		platform_config.flags,
	)
	if (window == nil) {
		logger(.ERROR, "SDL could not be initialised: %s", sdl.GetError())
		panic("initialisation error: failed to create window")
	}

	// blocks until window is set
	if !sdl.SyncWindow(window) {
		logger(.ERROR, "SDL failed to sync window: %s", sdl.GetError())
	}

	window_width, window_height = _get_window_size_pixels()
	logger(.DEBUG, "Window Size (Pixels): %d %d", window_width, window_height)

	// fill window position
	get_window_position()

	screen_width, screen_height = _get_window_size()
	logger(.DEBUG, "Screen Size: %d %d", screen_width, screen_height)

	window_density = _get_window_density(window)
	logger(.DEBUG, "Window Density: %.2f", window_density)

	gl_context = sdl.GL_CreateContext(window)
	if gl_context == nil {
		logger(.ERROR, "SDL failed to create OpenGL Context")
		panic("SDL failed to create OpenGL Context")
	}
	logger(.DEBUG, "SDL Created OpenGL Context")

	if !sdl.GL_MakeCurrent(window, gl_context) {
		logger(.ERROR, "SDL failed to bind OpenGL Context to window: %s", sdl.GetError())
		panic("SDL failed to bind OpenGL Context to window")
	}

	// load function pointers
	gl.load_up_to(MAJOR, MINOR, sdl.gl_set_proc_address)
	if err := gl.GetError(); err != 0 {
		logger(.ERROR, "Failed to load function pointers, code: %d", err)
	}

	// vsync, should allow to customise later
	set_swap_interval(platform_config.swap_interval)

	version := gl.GetString(gl.VERSION)
	logger(.DEBUG, "OpenGL Version: %s", version)

	// renderer
	renderer = renderer_init()

	// create placeholder texture
	create_placeholder_texture()

	// framebuffer
	default_canvas = create_canvas()

	// storage
	platform_storage_init()

	// audio
	audio_device = sdl.OpenAudioDevice(sdl.AUDIO_DEVICE_DEFAULT_PLAYBACK, nil)
	if audio_device == 0 {
		logger(.ERROR, "Title storage could not be opened: %s", sdl.GetError())
		panic("initialisation error: failed to open audio device")
	}

	// fonts
	if !ttf.Init() {
		logger(.ERROR, "ttf failed to initialise: %s", sdl.GetError())
	}
	text_engine = ttf.CreateSurfaceTextEngine()
	logger(.DEBUG, "Created SDL3_ttf engine, version: %d", ttf.Version())

	debug_font_handle = load_font_from_mem(debug_font_data, debug_font_size)
}

get_canvas_info :: proc(canvas_handle: int) -> engine.CanvasInfo {
	c := get_canvas(canvas_handle)
	return engine.CanvasInfo{width = c.width, height = c.height, texture_handle = c.texture_handle}
}

get_canvas_dimensions :: proc(canvas_handle: int) -> (width: int, height: int) {
	// NOTE: normalise by pixel density, not sure if this will cause issues for other things?
	c := get_canvas(canvas_handle)
	return int(f32(c.width) / window_density), int(f32(c.height) / window_density)
}


begin_frame :: proc() {
	attach_canvas(default_canvas)
	set_blend_mode(.ALPHA)
}

end_frame :: proc() {
	detach_framebufferobject()
	set_blend_mode(.ALPHA)

	// clear screen buffer
	clear_screen(engine.WHITE)

	// present frame buffer
	c := get_canvas(default_canvas)
	present_framebufferobject(c)

	renderer_flush(renderer)

	if !sdl.GL_SwapWindow(window) {
		logger(.ERROR, "Failed to swap buffers")
	}
}

get_page_size :: proc() -> i32 {
	return sdl.GetSystemPageSize()
}

clear_screen :: proc(color: engine.Color) {
	renderer_flush(renderer)
	gl_color := engine_color_to_gl_color(color)
	gl.ClearColor(gl_color.r, gl_color.g, gl_color.b, gl_color.a)
	gl.Clear(gl.COLOR_BUFFER_BIT)
}

draw_circle :: proc(circle: engine.Circle, color: engine.Color) {
	renderer_flush(renderer)

	gl_color := engine_color_to_gl_color(color)
	t_x, t_y, t_s, t_r := camera_translation_position(
		circle.position.x,
		circle.position.y,
		circle.radius * 2,
		circle.radius * 2,
		1,
	)

	angle := 2 * math.PI / NUM_CIRCLE_SEGMENTS

	rot: f32 = 0 // track rotation of angle
	radius: f32 = 0.5 // should make this a constant
	for _ in 0 ..< NUM_CIRCLE_SEGMENTS {
		x := radius * math.cos(rot)
		y := radius * math.sin(rot)
		renderer_push_vertex(
			renderer,
			{x + 0.5, y - 0.5, 0, 1},
			{gl_color.r, gl_color.g, gl_color.b, gl_color.a},
			{0, 0},
		)

		rot += f32(angle)
		x = radius * math.cos(rot)
		y = radius * math.sin(rot)
		renderer_push_vertex(
			renderer,
			{x + 0.5, y - 0.5, 0, 1},
			{gl_color.r, gl_color.g, gl_color.b, gl_color.a},
			{0, 0},
		)

		renderer_push_vertex(
			renderer,
			{0.5, -0.5, 0, 1},
			{gl_color.r, gl_color.g, gl_color.b, gl_color.a},
			{0, 0},
		)
	}
	defer renderer_clear_vertices(renderer)

	gl.BindTextureUnit(0, placeholder_texture.target)

	transformation := renderer_get_transformation_matrix(
		renderer^,
		t_x,
		t_y,
		circle.radius * 2,
		circle.radius * 2,
		t_s,
		t_r,
	)
	gl.ProgramUniformMatrix4fv(
		renderer.shader_program.vertex_shader_program,
		renderer.projection_location,
		1,
		gl.FALSE,
		&transformation[0][0],
	)

	gl.BindVertexArray(renderer.vao)
	gl.BindBuffer(gl.ARRAY_BUFFER, renderer.vbo)
	gl.BufferSubData(
		gl.ARRAY_BUFFER,
		0,
		renderer.vertices_count * size_of(RendererVertex),
		&renderer.vertices_data,
	)
	gl.DrawArrays(gl.TRIANGLES, 0, i32(renderer.vertices_count))

}

draw_rect :: proc(rect: engine.Rect, color: engine.Color) {
	renderer_flush(renderer)
	gl_color := engine_color_to_gl_color(color)

	t_x, t_y, t_s, t_r := camera_translation_position(rect.x, rect.y, rect.width, rect.height, 1)

	renderer_push_vertex(
		renderer,
		{0, 0, 0, 1},
		{gl_color.r, gl_color.g, gl_color.b, gl_color.a},
		{0, 0},
	)
	renderer_push_vertex(
		renderer,
		{0, -1, 0, 1},
		{gl_color.r, gl_color.g, gl_color.b, gl_color.a},
		{0, 0},
	)
	renderer_push_vertex(
		renderer,
		{1, 0, 0, 1},
		{gl_color.r, gl_color.g, gl_color.b, gl_color.a},
		{0, 0},
	)
	renderer_push_vertex(
		renderer,
		{1, 0, 0, 1},
		{gl_color.r, gl_color.g, gl_color.b, gl_color.a},
		{0, 0},
	)
	renderer_push_vertex(
		renderer,
		{1, -1, 0, 1},
		{gl_color.r, gl_color.g, gl_color.b, gl_color.a},
		{0, 0},
	)
	renderer_push_vertex(
		renderer,
		{0, -1, 0, 1},
		{gl_color.r, gl_color.g, gl_color.b, gl_color.a},
		{0, 0},
	)
	defer renderer_clear_vertices(renderer)


	gl.BindTextureUnit(0, placeholder_texture.target)

	transformation := renderer_get_transformation_matrix(
		renderer^,
		t_x,
		t_y,
		rect.width,
		rect.height,
		t_s,
		t_r,
	)
	gl.ProgramUniformMatrix4fv(
		renderer.shader_program.vertex_shader_program,
		renderer.projection_location,
		1,
		gl.FALSE,
		&transformation[0][0],
	)

	gl.BindVertexArray(renderer.vao)
	gl.BindBuffer(gl.ARRAY_BUFFER, renderer.vbo)
	gl.BufferSubData(
		gl.ARRAY_BUFFER,
		0,
		renderer.vertices_count * size_of(RendererVertex),
		&renderer.vertices_data,
	)
	gl.DrawArrays(gl.TRIANGLES, 0, i32(renderer.vertices_count))
}

draw_rect_line :: proc(rect: engine.Rect, color: engine.Color) {
	renderer_flush(renderer)

	gl_color := engine_color_to_gl_color(color)
	t_x, t_y, t_s, t_r := camera_translation_position(rect.x, rect.y, rect.width, rect.height, 1)

	renderer_push_vertex(
		renderer,
		{0, 0, 0, 1},
		{gl_color.r, gl_color.g, gl_color.b, gl_color.a},
		{0, 0},
	)
	renderer_push_vertex(
		renderer,
		{0, -1, 0, 1},
		{gl_color.r, gl_color.g, gl_color.b, gl_color.a},
		{0, 0},
	)
	renderer_push_vertex(
		renderer,
		{1, -1, 0, 1},
		{gl_color.r, gl_color.g, gl_color.b, gl_color.a},
		{0, 0},
	)
	renderer_push_vertex(
		renderer,
		{1, 0, 0, 1},
		{gl_color.r, gl_color.g, gl_color.b, gl_color.a},
		{0, 0},
	)
	defer renderer_clear_vertices(renderer)

	gl.BindTextureUnit(0, placeholder_texture.target)

	transformation := renderer_get_transformation_matrix(
		renderer^,
		t_x,
		t_y,
		rect.width,
		rect.height,
		t_s,
		t_r,
	)
	gl.ProgramUniformMatrix4fv(
		renderer.shader_program.vertex_shader_program,
		renderer.projection_location,
		1,
		gl.FALSE,
		&transformation[0][0],
	)

	gl.BindVertexArray(renderer.vao)
	gl.BindBuffer(gl.ARRAY_BUFFER, renderer.vbo)
	gl.BufferSubData(
		gl.ARRAY_BUFFER,
		0,
		renderer.vertices_count * size_of(RendererVertex),
		&renderer.vertices_data,
	)

	// set to line mode then reset back to fill
	gl.PolygonMode(gl.FRONT_AND_BACK, gl.LINE)
	defer gl.PolygonMode(gl.FRONT_AND_BACK, gl.FILL)

	gl.DrawArrays(gl.LINE_LOOP, 0, i32(renderer.vertices_count))
}

draw_line :: proc(x1, y1, x2, y2: f64, color: engine.Color) {
	renderer_flush(renderer)

	gl_color := engine_color_to_gl_color(color)

	x, y := f32((x2 - x1)), f32((y2 - y1))
	radius := math.sqrt(x * x + y * y)
	if radius == 0 do return

	t_x, t_y, t_s, t_r := camera_translation_position(x1, y1, f64(radius), f64(radius), 1)

	// set center (x1, y1)
	renderer_push_vertex(
		renderer,
		{0, 0, 0, 1},
		{gl_color.r, gl_color.g, gl_color.b, gl_color.a},
		{0, 0},
	)
	renderer_push_vertex(
		renderer,
		{x / radius, -y / radius, 0, 1},
		{gl_color.r, gl_color.g, gl_color.b, gl_color.a},
		{0, 0},
	)
	defer renderer_clear_vertices(renderer)

	gl.BindTextureUnit(0, placeholder_texture.target)

	transformation := renderer_get_transformation_matrix(
		renderer^,
		t_x,
		t_y,
		f64(radius),
		f64(radius),
		t_s,
		t_r,
	)
	gl.ProgramUniformMatrix4fv(
		renderer.shader_program.vertex_shader_program,
		renderer.projection_location,
		1,
		gl.FALSE,
		&transformation[0][0],
	)

	gl.BindVertexArray(renderer.vao)
	gl.BindBuffer(gl.ARRAY_BUFFER, renderer.vbo)
	gl.BufferSubData(
		gl.ARRAY_BUFFER,
		0,
		renderer.vertices_count * size_of(RendererVertex),
		&renderer.vertices_data,
	)

	// set to line mode then reset back to fill
	gl.PolygonMode(gl.FRONT_AND_BACK, gl.LINE)
	defer gl.PolygonMode(gl.FRONT_AND_BACK, gl.FILL)

	gl.DrawArrays(gl.LINE_LOOP, 0, i32(renderer.vertices_count))
}

draw_arc :: proc(
	center: engine.Vector2,
	radius, start_angle, end_angle, thickness: f32,
	color: engine.Color,
) {
	logger(.ERROR, "NOT IMPLEMENTED")
}

set_clip_rect :: proc(rect: engine.Rect) {
	renderer_flush(renderer)
	t_x, t_y, t_s, _ := camera_translation_position(rect.x, rect.y, rect.width, rect.height, 1)
	gl.Enable(gl.SCISSOR_TEST)
	gl.Scissor(
		i32(t_x * f64(window_density)),
		i32(f64(window_height) - (t_y + rect.height * t_s) * f64(window_density)),
		i32(rect.width * t_s * f64(window_density)),
		i32(rect.height * t_s * f64(window_density)),
	)
}

end_clip_rect :: proc() {
	renderer_flush(renderer)
	gl.Disable(gl.SCISSOR_TEST)
}

// NOTE: i added stretch_x and stretch_y so that you can flex and fit tiles together
// i.e. 9 slice fitting in the clay renderer. im not too sure if i like the
// interface of adding stretch as params vs something like sdl.RenderTextureRotated
// where you just provide src and dest rect. Lets see how annoying this is. STRETCH IS
// ALSO PRE SCALE STRETCH IN PIXELS.
draw_sprite :: proc(
	position: engine.Vector2,
	scale, rotation: f64,
	pivot: engine.Vector2,
	texture_handle: int,
	texture_rect: engine.Rect,
	color: engine.Color,
	flip_x, flip_y: bool,
	stretch_x, stretch_y: int,
) {
	gl_color := engine_color_to_gl_color(color)
	texture := get_texture(texture_handle)

	if renderer.current_texture != texture.target || renderer.vertices_count + 6 > MAX_VERTICES {
		renderer_flush(renderer)
		renderer.current_texture = texture.target
	}

	t_x, t_y, t_s, t_r := camera_translation_position(
		position.x + pivot.x,
		position.y + pivot.y,
		texture_rect.width,
		texture_rect.height,
		scale,
	)

	// calculate relative position
	u0 := f32(texture_rect.x / f64(texture.width))
	v0 := f32(texture_rect.y / f64(texture.height))
	u1 := f32((texture_rect.x + texture_rect.width) / f64(texture.width))
	v1 := f32((texture_rect.y + texture_rect.height) / f64(texture.height))

	start := renderer.vertices_count

	// push vertices
	renderer_push_vertex(
		renderer,
		{0, 0, 0, 1},
		{gl_color.r, gl_color.g, gl_color.b, gl_color.a},
		{u0, v0},
	)
	renderer_push_vertex(
		renderer,
		{0, -1, 0, 1},
		{gl_color.r, gl_color.g, gl_color.b, gl_color.a},
		{u0, v1},
	)
	renderer_push_vertex(
		renderer,
		{1, 0, 0, 1},
		{gl_color.r, gl_color.g, gl_color.b, gl_color.a},
		{u1, v0},
	)
	renderer_push_vertex(
		renderer,
		{1, 0, 0, 1},
		{gl_color.r, gl_color.g, gl_color.b, gl_color.a},
		{u1, v0},
	)
	renderer_push_vertex(
		renderer,
		{1, -1, 0, 1},
		{gl_color.r, gl_color.g, gl_color.b, gl_color.a},
		{u1, v1},
	)
	renderer_push_vertex(
		renderer,
		{0, -1, 0, 1},
		{gl_color.r, gl_color.g, gl_color.b, gl_color.a},
		{u0, v1},
	)

	model := renderer_get_model_matrix(
		renderer^,
		t_x,
		t_y,
		texture_rect.width,
		texture_rect.height,
		t_s,
		f32(rotation) + t_r,
		flip_x,
		flip_y,
		f64(stretch_x),
		f64(stretch_y),
	)

	for i in start ..< renderer.vertices_count {
		renderer.vertices_data[i].position = apply_model_matrix(
			model,
			renderer.vertices_data[i].position,
		)
	}

}

set_swap_interval :: proc(swap_interval: engine.SwapInterval) {

	// convert to sdl mapping
	swap := c.int(swap_interval) - 1

	if !sdl.GL_SetSwapInterval(swap) {
		logger(.ERROR, "Failed to set swap interval: %d %s", swap, sdl.GetError())
		if !sdl.GL_SetSwapInterval(1) {
			swap = 1
			logger(.ERROR, "Failed to set fallback swap interval: %s", sdl.GetError())
		}
	}

	info := ""
	switch engine.SwapInterval(swap + 1) {
	case .ADAPTIVE_SYNC:
		info = "ADAPTIVE_SYNC"
	case .IMMEDIATE:
		info = "IMMEDIATE"
	case .VSYNC:
		info = "VSYNC"
	}

	logger(.DEBUG, "Set swap interval to %s", info)
}

apply_model_matrix :: proc(model: glsl.mat4, position: [4]f32) -> [4]f32 {
	p := position
	p.y = -p.y
	p = model * p
	p.y = -p.y
	return p
}

@(private)
_measure_text :: proc(font_handle: int, text: string) -> (int, int) {
	w, h: c.int
	_font := fonts[font_handle]
	if !ttf.GetStringSize(_font.font, raw_data(text), len(text), &w, &h) {
		return 0, 0
	}
	return int(w), int(h)
}

measure_text :: proc(font_handle: int, text: string) -> (width: int, height: int) {
	if font_handle == -1 {
		return _measure_text(debug_font_handle, text)
	}
	if font_handle < 0 || font_handle >= len(fonts) do return 0, 0
	return _measure_text(font_handle, text)
}

draw_text :: proc(position: engine.Vector2, text: string, font_handle: int, color: engine.Color) {
	_draw_text(position, text, font_handle, 1, color)
}

// NOTE: making a wrapper for the debug text. This is a preloaded font so that
// you can quickly print to screen without loading your own.
@(private)
_draw_text :: proc(
	position: engine.Vector2,
	text: string,
	font_handle: int,
	scale: f64,
	color: engine.Color,
) {
	font_atlas := _get_font(font_handle)
	x, y := position.x, position.y
	for r in text {
		if r == '\n' {
			x = position.x
			y += f64(font_atlas.line_skip) * scale
			continue
		}

		if r < GLYPH_FIRST || r > GLYPH_LAST do continue

		g := font_atlas.glyphs[r - GLYPH_FIRST]
		draw_sprite(
			{x, y},
			scale,
			0,
			{0, 0},
			font_atlas.texture_handle,
			g.src,
			color,
			false,
			false,
			0,
			0,
		)
		x += f64(g.advance) * scale
	}
}


draw_debug_text :: proc(position: engine.Vector2, text: string, scale: f32, color: engine.Color) {
	_draw_text(position, text, debug_font_handle, f64(scale), color)
}

attach_camera :: proc(cam: ^engine.Camera2D) {
	render_cam = cam
}

detach_camera :: proc() {
	render_cam = nil
}

get_performance_frequency :: proc() -> u64 {
	return sdl.GetPerformanceFrequency()
}

get_performance_counter :: proc() -> u64 {
	return sdl.GetPerformanceCounter()
}


// gets the file size in bytes of the file located at the specific path
// returns 0 when it cannot be retrived
get_file_size :: proc(path: cstring) -> int {
	outSize: u64
	if (!sdl.GetStorageFileSize(platform_storage.title, path, &outSize)) {
		logger(.ERROR, "failed to get file size: %s", sdl.GetError())
		return 0
	}
	return cast(int)outSize
}

// loads contents of the file into the user provided buffer
load_file :: proc(path: cstring, buffer: rawptr, size: int) -> bool {
	if (!sdl.ReadStorageFile(platform_storage.title, path, buffer, cast(u64)size)) {
		logger(.ERROR, "failed to read file at %s: %s", path, sdl.GetError())
		return false
	}
	return true
}

write_file :: proc(path: string, buffer: rawptr, size: int, storage: engine.Storage) -> bool {
	cpath := strings.clone_to_cstring(path, context.temp_allocator)

	// open and close writer
	ok := platform_storage_init_writer(storage)
	if !ok do return false
	defer platform_storage_destroy_writer()

	if !sdl.WriteStorageFile(platform_storage.writable, cpath, buffer, cast(u64)size) {
		logger(.ERROR, "failed to write file at %s: %s", cpath, sdl.GetError())
		return false
	}
	return true
}

create_placeholder_texture :: proc() {
	target: u32
	width: i32 = 1
	height: i32 = 1
	image := []u8{255, 255, 255, 255}
	gl.CreateTextures(gl.TEXTURE_2D, 1, &target)

	gl.TextureParameteri(target, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE)
	gl.TextureParameteri(target, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE)
	gl.TextureParameteri(target, gl.TEXTURE_MIN_FILTER, platform_config.scale_mode)
	gl.TextureParameteri(target, gl.TEXTURE_MAG_FILTER, platform_config.scale_mode)

	gl.TextureStorage2D(target, 1, gl.RGB8, i32(width), i32(height))
	gl.TextureSubImage2D(
		target,
		0,
		0,
		0,
		i32(width),
		i32(height),
		gl.RGBA,
		gl.UNSIGNED_BYTE,
		&image[0],
	)
	placeholder_texture = RendererTexture {
		target   = target,
		width    = int(width),
		height   = int(height),
		channels = 4,
		bpp      = 4,
	}
	logger(.DEBUG, "Created placeholder texture")
}

initialise_texture_target :: proc(target: ^u32, width, height: int) {
	gl.CreateTextures(gl.TEXTURE_2D, 1, target)

	gl.TextureParameteri(target^, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE)
	gl.TextureParameteri(target^, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE)
	gl.TextureParameteri(target^, gl.TEXTURE_MIN_FILTER, platform_config.scale_mode)
	gl.TextureParameteri(target^, gl.TEXTURE_MAG_FILTER, platform_config.scale_mode)

	gl.TextureStorage2D(target^, 1, gl.RGBA8, i32(width), i32(height))
	gl.GenerateTextureMipmap(target^)
}

get_texture :: proc(texture_handle: int) -> RendererTexture {
	if texture_handle < 0 || texture_handle > len(textures) - 1 {
		logger(.ERROR, "Failed to get texture from handle: %d", texture_handle)
		return placeholder_texture
	}
	texture := textures[texture_handle]
	return texture
}

@(private)
_get_font :: proc(font_handle: int) -> FontAtlas {
	if font_handle < 0 || font_handle > len(fonts) - 1 {
		logger(.ERROR, "Failed to get font from handle: %d", font_handle)
		// TODO: replace with placeholder
		return fonts[debug_font_handle]
	}
	font := fonts[font_handle]
	return font
}


create_texture :: proc(width, height, channels, bpp: int, data: ^u32) -> int {
	target: u32
	gl.CreateTextures(gl.TEXTURE_2D, 1, &target)

	gl.TextureParameteri(target, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE)
	gl.TextureParameteri(target, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE)
	gl.TextureParameteri(target, gl.TEXTURE_MIN_FILTER, platform_config.scale_mode)
	gl.TextureParameteri(target, gl.TEXTURE_MAG_FILTER, platform_config.scale_mode)

	internal_format := (channels == 4 ? gl.RGBA8 : gl.RGB8)
	gl.TextureStorage2D(target, 1, u32(internal_format), i32(width), i32(height))
	gl.TextureSubImage2D(target, 0, 0, 0, i32(width), i32(height), gl.RGBA, gl.UNSIGNED_BYTE, data)
	logger(.DEBUG, "Texture created")
	gl.GenerateTextureMipmap(target)

	append(
		&textures,
		RendererTexture {
			target = target,
			channels = channels,
			bpp = bpp,
			width = width,
			height = height,
		},
	)
	return len(textures) - 1
}


/*
	 Destroys all textures, should always be called as a placeholder is created in the init procedure.
*/
destroy_all_textures :: proc() {
	gl.DeleteTextures(1, &placeholder_texture.target)
	for &texture in textures {
		gl.DeleteTextures(1, &texture.target)
	}
	delete(textures)
}

destroy_all_fonts :: proc() {
	for font in fonts {
		ttf.CloseFont(font.font)
	}
	delete(fonts)
}


shutdown :: proc() {

	logger(.DEBUG, "Shutting down...")
	if (gamepad != nil) {
		sdl.CloseGamepad(gamepad)
		gamepad = nil
	}

	destroy_fragment_shaders()

	// destory textures
	destroy_all_textures()

	// destroy canvas
	destroy_all_canvas()

	// destory fonts
	destroy_all_fonts()

	// destory cursors
	destroy_all_cursors()

	// shutdown audio
	sdl.CloseAudioDevice(audio_device)

	// shutdown fonts
	ttf.DestroySurfaceTextEngine(text_engine)
	ttf.Quit()

	// platform
	platform_storage_destroy()
	platform_config_destroy(platform_config)

	// renderer
	renderer_destroy(renderer)

	// gl context
	sdl.GL_DestroyContext(gl_context)

	sdl.DestroyWindow(window)
	sdl.Quit()
}


// returns the size of the window client area, this may differ from
// get_window_size_pixels on high dpi displays which gets the real client area
// they can be standardised with get_window_density
get_window_size :: #force_inline proc() -> (int, int) {
	return screen_width, screen_height
}

@(private)
_get_window_size :: #force_inline proc() -> (int, int) {
	w, h: i32
	if (!sdl.GetWindowSize(window, &w, &h)) {
		logger(.ERROR, "failed to get window size %s", sdl.GetError())
		return 0, 0
	}
	return int(w), int(h)
}

get_window_size_pixels :: #force_inline proc() -> (int, int) {
	return window_width, window_height
}

@(private)
_get_window_size_pixels :: #force_inline proc() -> (int, int) {
	w, h: i32
	if (!sdl.GetWindowSizeInPixels(window, &w, &h)) {
		logger(.ERROR, "failed to get window size %s", sdl.GetError())
		return 0, 0
	}
	return int(w), int(h)
}

get_window_density :: proc() -> f32 {
	return window_density
}

@(private)
_get_window_density :: #force_inline proc(window: ^sdl.Window) -> f32 {
	return sdl.GetWindowPixelDensity(window)
}


// input
sdl_mouse_mapping :: [?]int {
	sdl.BUTTON_LEFT   = int(engine.InputType.INPUT_MOUSE_BUTTON_LEFT),
	sdl.BUTTON_MIDDLE = int(engine.InputType.INPUT_MOUSE_BUTTON_MIDDLE),
	sdl.BUTTON_RIGHT  = int(engine.InputType.INPUT_MOUSE_BUTTON_RIGHT),
	sdl.BUTTON_X1     = int(engine.InputType.INPUT_MOUSE_BUTTON_X1),
	sdl.BUTTON_X2     = int(engine.InputType.INPUT_MOUSE_BUTTON_X2),
}
sdl_gamepad_mapping :: [?]int {
	sdl.GamepadButton.SOUTH          = int(engine.InputType.INPUT_GAMEPAD_BUTTON_A),
	sdl.GamepadButton.EAST           = int(engine.InputType.INPUT_GAMEPAD_BUTTON_B),
	sdl.GamepadButton.WEST           = int(engine.InputType.INPUT_GAMEPAD_BUTTON_X),
	sdl.GamepadButton.NORTH          = int(engine.InputType.INPUT_GAMEPAD_BUTTON_Y),
	sdl.GamepadButton.BACK           = int(engine.InputType.INPUT_GAMEPAD_BUTTON_SELECT),
	sdl.GamepadButton.GUIDE          = int(engine.InputType.INPUT_GAMEPAD_BUTTON_HOME),
	sdl.GamepadButton.START          = int(engine.InputType.INPUT_GAMEPAD_BUTTON_START),
	sdl.GamepadButton.LEFT_STICK     = int(engine.InputType.INPUT_GAMEPAD_BUTTON_LEFT_STICK),
	sdl.GamepadButton.RIGHT_STICK    = int(engine.InputType.INPUT_GAMEPAD_BUTTON_RIGHT_STICK),
	sdl.GamepadButton.LEFT_SHOULDER  = int(engine.InputType.INPUT_GAMEPAD_BUTTON_LEFT_SHOULDER),
	sdl.GamepadButton.RIGHT_SHOULDER = int(engine.InputType.INPUT_GAMEPAD_BUTTON_RIGHT_SHOULDER),
	sdl.GamepadButton.DPAD_UP        = int(engine.InputType.INPUT_GAMEPAD_BUTTON_DPAD_UP),
	sdl.GamepadButton.DPAD_DOWN      = int(engine.InputType.INPUT_GAMEPAD_BUTTON_DPAD_DOWN),
	sdl.GamepadButton.DPAD_LEFT      = int(engine.InputType.INPUT_GAMEPAD_BUTTON_DPAD_LEFT),
	sdl.GamepadButton.DPAD_RIGHT     = int(engine.InputType.INPUT_GAMEPAD_BUTTON_DPAD_RIGHT),
	sdl.GamepadButton.MISC1          = int(engine.InputType.INPUT_GAMEPAD_BUTTON_MISC1),
	sdl.GamepadButton.RIGHT_PADDLE1  = int(engine.InputType.INPUT_GAMEPAD_BUTTON_PADDLE1_RIGHT),
	sdl.GamepadButton.LEFT_PADDLE1   = int(engine.InputType.INPUT_GAMEPAD_BUTTON_PADDLE1_LEFT),
	sdl.GamepadButton.RIGHT_PADDLE2  = int(engine.InputType.INPUT_GAMEPAD_BUTTON_PADDLE2_RIGHT),
	sdl.GamepadButton.LEFT_PADDLE2   = int(engine.InputType.INPUT_GAMEPAD_BUTTON_PADDLE2_LEFT),
	sdl.GamepadButton.TOUCHPAD       = int(engine.InputType.INPUT_GAMEPAD_BUTTON_TOUCHPAD),
	sdl.GamepadButton.MISC2          = int(engine.InputType.INPUT_GAMEPAD_BUTTON_MISC2),
	sdl.GamepadButton.MISC3          = int(engine.InputType.INPUT_GAMEPAD_BUTTON_MISC3),
	sdl.GamepadButton.MISC4          = int(engine.InputType.INPUT_GAMEPAD_BUTTON_MISC4),
	sdl.GamepadButton.MISC5          = int(engine.InputType.INPUT_GAMEPAD_BUTTON_MISC5),
	sdl.GamepadButton.MISC6          = int(engine.InputType.INPUT_GAMEPAD_BUTTON_MISC6),
}
sdl_gamepad_axis_mapping :: [?]int {
	sdl.GamepadAxis.LEFTX         = int(engine.InputType.INPUT_GAMEPAD_AXIS_LEFTX),
	sdl.GamepadAxis.LEFTY         = int(engine.InputType.INPUT_GAMEPAD_AXIS_LEFTY),
	sdl.GamepadAxis.RIGHTX        = int(engine.InputType.INPUT_GAMEPAD_AXIS_RIGHTX),
	sdl.GamepadAxis.RIGHTY        = int(engine.InputType.INPUT_GAMEPAD_AXIS_RIGHTY),
	sdl.GamepadAxis.LEFT_TRIGGER  = int(engine.InputType.INPUT_GAMEPAD_AXIS_LEFT_TRIGGER),
	sdl.GamepadAxis.RIGHT_TRIGGER = int(engine.InputType.INPUT_GAMEPAD_AXIS_RIGHT_TRIGGER),
}

sdl_key_mapping :: #partial #sparse[sdl.Scancode]Maybe(engine.InputType) {
	.A                    = .INPUT_KEY_A,
	.B                    = .INPUT_KEY_B,
	.C                    = .INPUT_KEY_C,
	.D                    = .INPUT_KEY_D,
	.E                    = .INPUT_KEY_E,
	.F                    = .INPUT_KEY_F,
	.G                    = .INPUT_KEY_G,
	.H                    = .INPUT_KEY_H,
	.I                    = .INPUT_KEY_I,
	.J                    = .INPUT_KEY_J,
	.K                    = .INPUT_KEY_K,
	.L                    = .INPUT_KEY_L,
	.M                    = .INPUT_KEY_M,
	.N                    = .INPUT_KEY_N,
	.O                    = .INPUT_KEY_O,
	.P                    = .INPUT_KEY_P,
	.Q                    = .INPUT_KEY_Q,
	.R                    = .INPUT_KEY_R,
	.S                    = .INPUT_KEY_S,
	.T                    = .INPUT_KEY_T,
	.U                    = .INPUT_KEY_U,
	.V                    = .INPUT_KEY_V,
	.W                    = .INPUT_KEY_W,
	.X                    = .INPUT_KEY_X,
	.Y                    = .INPUT_KEY_Y,
	.Z                    = .INPUT_KEY_Z,
	._1                   = .INPUT_KEY_1,
	._2                   = .INPUT_KEY_2,
	._3                   = .INPUT_KEY_3,
	._4                   = .INPUT_KEY_4,
	._5                   = .INPUT_KEY_5,
	._6                   = .INPUT_KEY_6,
	._7                   = .INPUT_KEY_7,
	._8                   = .INPUT_KEY_8,
	._9                   = .INPUT_KEY_9,
	._0                   = .INPUT_KEY_0,
	.RETURN               = .INPUT_KEY_RETURN,
	.ESCAPE               = .INPUT_KEY_ESCAPE,
	.BACKSPACE            = .INPUT_KEY_BACKSPACE,
	.TAB                  = .INPUT_KEY_TAB,
	.SPACE                = .INPUT_KEY_SPACE,
	.MINUS                = .INPUT_KEY_MINUS,
	.EQUALS               = .INPUT_KEY_EQUALS,
	.LEFTBRACKET          = .INPUT_KEY_LEFTBRACKET,
	.RIGHTBRACKET         = .INPUT_KEY_RIGHTBRACKET,
	.BACKSLASH            = .INPUT_KEY_BACKSLASH,
	.NONUSHASH            = .INPUT_KEY_NONUSHASH,
	.SEMICOLON            = .INPUT_KEY_SEMICOLON,
	.APOSTROPHE           = .INPUT_KEY_APOSTROPHE,
	.GRAVE                = .INPUT_KEY_GRAVE,
	.COMMA                = .INPUT_KEY_COMMA,
	.PERIOD               = .INPUT_KEY_PERIOD,
	.SLASH                = .INPUT_KEY_SLASH,
	.CAPSLOCK             = .INPUT_KEY_CAPSLOCK,
	.F1                   = .INPUT_KEY_F1,
	.F2                   = .INPUT_KEY_F2,
	.F3                   = .INPUT_KEY_F3,
	.F4                   = .INPUT_KEY_F4,
	.F5                   = .INPUT_KEY_F5,
	.F6                   = .INPUT_KEY_F6,
	.F7                   = .INPUT_KEY_F7,
	.F8                   = .INPUT_KEY_F8,
	.F9                   = .INPUT_KEY_F9,
	.F10                  = .INPUT_KEY_F10,
	.F11                  = .INPUT_KEY_F11,
	.F12                  = .INPUT_KEY_F12,
	.PRINTSCREEN          = .INPUT_KEY_PRINTSCREEN,
	.SCROLLLOCK           = .INPUT_KEY_SCROLLLOCK,
	.PAUSE                = .INPUT_KEY_PAUSE,
	.INSERT               = .INPUT_KEY_INSERT,
	.HOME                 = .INPUT_KEY_HOME,
	.PAGEUP               = .INPUT_KEY_PAGEUP,
	.DELETE               = .INPUT_KEY_DELETE,
	.END                  = .INPUT_KEY_END,
	.PAGEDOWN             = .INPUT_KEY_PAGEDOWN,
	.RIGHT                = .INPUT_KEY_RIGHT,
	.LEFT                 = .INPUT_KEY_LEFT,
	.DOWN                 = .INPUT_KEY_DOWN,
	.UP                   = .INPUT_KEY_UP,
	.NUMLOCKCLEAR         = .INPUT_KEY_NUMLOCKCLEAR,
	.KP_DIVIDE            = .INPUT_KEY_KP_DIVIDE,
	.KP_MULTIPLY          = .INPUT_KEY_KP_MULTIPLY,
	.KP_MINUS             = .INPUT_KEY_KP_MINUS,
	.KP_PLUS              = .INPUT_KEY_KP_PLUS,
	.KP_ENTER             = .INPUT_KEY_KP_ENTER,
	.KP_1                 = .INPUT_KEY_KP_1,
	.KP_2                 = .INPUT_KEY_KP_2,
	.KP_3                 = .INPUT_KEY_KP_3,
	.KP_4                 = .INPUT_KEY_KP_4,
	.KP_5                 = .INPUT_KEY_KP_5,
	.KP_6                 = .INPUT_KEY_KP_6,
	.KP_7                 = .INPUT_KEY_KP_7,
	.KP_8                 = .INPUT_KEY_KP_8,
	.KP_9                 = .INPUT_KEY_KP_9,
	.KP_0                 = .INPUT_KEY_KP_0,
	.KP_PERIOD            = .INPUT_KEY_KP_PERIOD,
	.NONUSBACKSLASH       = .INPUT_KEY_NONUSBACKSLASH,
	.APPLICATION          = .INPUT_KEY_APPLICATION,
	.POWER                = .INPUT_KEY_POWER,
	.KP_EQUALS            = .INPUT_KEY_KP_EQUALS,
	.F13                  = .INPUT_KEY_F13,
	.F14                  = .INPUT_KEY_F14,
	.F15                  = .INPUT_KEY_F15,
	.F16                  = .INPUT_KEY_F16,
	.F17                  = .INPUT_KEY_F17,
	.F18                  = .INPUT_KEY_F18,
	.F19                  = .INPUT_KEY_F19,
	.F20                  = .INPUT_KEY_F20,
	.F21                  = .INPUT_KEY_F21,
	.F22                  = .INPUT_KEY_F22,
	.F23                  = .INPUT_KEY_F23,
	.F24                  = .INPUT_KEY_F24,
	.EXECUTE              = .INPUT_KEY_EXECUTE,
	.HELP                 = .INPUT_KEY_HELP,
	.MENU                 = .INPUT_KEY_MENU,
	.SELECT               = .INPUT_KEY_SELECT,
	.STOP                 = .INPUT_KEY_STOP,
	.AGAIN                = .INPUT_KEY_AGAIN,
	.UNDO                 = .INPUT_KEY_UNDO,
	.CUT                  = .INPUT_KEY_CUT,
	.COPY                 = .INPUT_KEY_COPY,
	.PASTE                = .INPUT_KEY_PASTE,
	.FIND                 = .INPUT_KEY_FIND,
	.MUTE                 = .INPUT_KEY_MUTE,
	.VOLUMEUP             = .INPUT_KEY_VOLUMEUP,
	.VOLUMEDOWN           = .INPUT_KEY_VOLUMEDOWN,
	.KP_COMMA             = .INPUT_KEY_KP_COMMA,
	.KP_EQUALSAS400       = .INPUT_KEY_KP_EQUALSAS400,
	.INTERNATIONAL1       = .INPUT_KEY_INTERNATIONAL1,
	.INTERNATIONAL2       = .INPUT_KEY_INTERNATIONAL2,
	.INTERNATIONAL3       = .INPUT_KEY_INTERNATIONAL3,
	.INTERNATIONAL4       = .INPUT_KEY_INTERNATIONAL4,
	.INTERNATIONAL5       = .INPUT_KEY_INTERNATIONAL5,
	.INTERNATIONAL6       = .INPUT_KEY_INTERNATIONAL6,
	.INTERNATIONAL7       = .INPUT_KEY_INTERNATIONAL7,
	.INTERNATIONAL8       = .INPUT_KEY_INTERNATIONAL8,
	.INTERNATIONAL9       = .INPUT_KEY_INTERNATIONAL9,
	.LANG1                = .INPUT_KEY_LANG1,
	.LANG2                = .INPUT_KEY_LANG2,
	.LANG3                = .INPUT_KEY_LANG3,
	.LANG4                = .INPUT_KEY_LANG4,
	.LANG5                = .INPUT_KEY_LANG5,
	.LANG6                = .INPUT_KEY_LANG6,
	.LANG7                = .INPUT_KEY_LANG7,
	.LANG8                = .INPUT_KEY_LANG8,
	.LANG9                = .INPUT_KEY_LANG9,
	.ALTERASE             = .INPUT_KEY_ALTERASE,
	.SYSREQ               = .INPUT_KEY_SYSREQ,
	.CANCEL               = .INPUT_KEY_CANCEL,
	.CLEAR                = .INPUT_KEY_CLEAR,
	.PRIOR                = .INPUT_KEY_PRIOR,
	.RETURN2              = .INPUT_KEY_RETURN2,
	.SEPARATOR            = .INPUT_KEY_SEPARATOR,
	.OUT                  = .INPUT_KEY_OUT,
	.OPER                 = .INPUT_KEY_OPER,
	.CLEARAGAIN           = .INPUT_KEY_CLEARAGAIN,
	.CRSEL                = .INPUT_KEY_CRSEL,
	.EXSEL                = .INPUT_KEY_EXSEL,
	.KP_00                = .INPUT_KEY_KP_00,
	.KP_000               = .INPUT_KEY_KP_000,
	.THOUSANDSSEPARATOR   = .INPUT_KEY_THOUSANDSSEPARATOR,
	.DECIMALSEPARATOR     = .INPUT_KEY_DECIMALSEPARATOR,
	.CURRENCYUNIT         = .INPUT_KEY_CURRENCYUNIT,
	.CURRENCYSUBUNIT      = .INPUT_KEY_CURRENCYSUBUNIT,
	.KP_LEFTPAREN         = .INPUT_KEY_KP_LEFTPAREN,
	.KP_RIGHTPAREN        = .INPUT_KEY_KP_RIGHTPAREN,
	.KP_LEFTBRACE         = .INPUT_KEY_KP_LEFTBRACE,
	.KP_RIGHTBRACE        = .INPUT_KEY_KP_RIGHTBRACE,
	.KP_TAB               = .INPUT_KEY_KP_TAB,
	.KP_BACKSPACE         = .INPUT_KEY_KP_BACKSPACE,
	.KP_A                 = .INPUT_KEY_KP_A,
	.KP_B                 = .INPUT_KEY_KP_B,
	.KP_C                 = .INPUT_KEY_KP_C,
	.KP_D                 = .INPUT_KEY_KP_D,
	.KP_E                 = .INPUT_KEY_KP_E,
	.KP_F                 = .INPUT_KEY_KP_F,
	.KP_XOR               = .INPUT_KEY_KP_XOR,
	.KP_POWER             = .INPUT_KEY_KP_POWER,
	.KP_PERCENT           = .INPUT_KEY_KP_PERCENT,
	.KP_LESS              = .INPUT_KEY_KP_LESS,
	.KP_GREATER           = .INPUT_KEY_KP_GREATER,
	.KP_AMPERSAND         = .INPUT_KEY_KP_AMPERSAND,
	.KP_DBLAMPERSAND      = .INPUT_KEY_KP_DBLAMPERSAND,
	.KP_VERTICALBAR       = .INPUT_KEY_KP_VERTICALBAR,
	.KP_DBLVERTICALBAR    = .INPUT_KEY_KP_DBLVERTICALBAR,
	.KP_COLON             = .INPUT_KEY_KP_COLON,
	.KP_HASH              = .INPUT_KEY_KP_HASH,
	.KP_SPACE             = .INPUT_KEY_KP_SPACE,
	.KP_AT                = .INPUT_KEY_KP_AT,
	.KP_EXCLAM            = .INPUT_KEY_KP_EXCLAM,
	.KP_MEMSTORE          = .INPUT_KEY_KP_MEMSTORE,
	.KP_MEMRECALL         = .INPUT_KEY_KP_MEMRECALL,
	.KP_MEMCLEAR          = .INPUT_KEY_KP_MEMCLEAR,
	.KP_MEMADD            = .INPUT_KEY_KP_MEMADD,
	.KP_MEMSUBTRACT       = .INPUT_KEY_KP_MEMSUBTRACT,
	.KP_MEMMULTIPLY       = .INPUT_KEY_KP_MEMMULTIPLY,
	.KP_MEMDIVIDE         = .INPUT_KEY_KP_MEMDIVIDE,
	.KP_PLUSMINUS         = .INPUT_KEY_KP_PLUSMINUS,
	.KP_CLEAR             = .INPUT_KEY_KP_CLEAR,
	.KP_CLEARENTRY        = .INPUT_KEY_KP_CLEARENTRY,
	.KP_BINARY            = .INPUT_KEY_KP_BINARY,
	.KP_OCTAL             = .INPUT_KEY_KP_OCTAL,
	.KP_DECIMAL           = .INPUT_KEY_KP_DECIMAL,
	.KP_HEXADECIMAL       = .INPUT_KEY_KP_HEXADECIMAL,
	.LCTRL                = .INPUT_KEY_LCTRL,
	.LSHIFT               = .INPUT_KEY_LSHIFT,
	.LALT                 = .INPUT_KEY_LALT,
	.LGUI                 = .INPUT_KEY_LGUI,
	.RCTRL                = .INPUT_KEY_RCTRL,
	.RSHIFT               = .INPUT_KEY_RSHIFT,
	.RALT                 = .INPUT_KEY_RALT,
	.RGUI                 = .INPUT_KEY_RGUI,
	.MODE                 = .INPUT_KEY_MODE,
	.SLEEP                = .INPUT_KEY_SLEEP,
	.WAKE                 = .INPUT_KEY_WAKE,
	.CHANNEL_INCREMENT    = .INPUT_KEY_CHANNEL_INCREMENT,
	.CHANNEL_DECREMENT    = .INPUT_KEY_CHANNEL_DECREMENT,
	.MEDIA_PLAY           = .INPUT_KEY_MEDIA_PLAY,
	.MEDIA_PAUSE          = .INPUT_KEY_MEDIA_PAUSE,
	.MEDIA_RECORD         = .INPUT_KEY_MEDIA_RECORD,
	.MEDIA_FAST_FORWARD   = .INPUT_KEY_MEDIA_FAST_FORWARD,
	.MEDIA_REWIND         = .INPUT_KEY_MEDIA_REWIND,
	.MEDIA_NEXT_TRACK     = .INPUT_KEY_MEDIA_NEXT_TRACK,
	.MEDIA_PREVIOUS_TRACK = .INPUT_KEY_MEDIA_PREVIOUS_TRACK,
	.MEDIA_STOP           = .INPUT_KEY_MEDIA_STOP,
	.MEDIA_EJECT          = .INPUT_KEY_MEDIA_EJECT,
	.MEDIA_PLAY_PAUSE     = .INPUT_KEY_MEDIA_PLAY_PAUSE,
	.MEDIA_SELECT         = .INPUT_KEY_MEDIA_SELECT,
	.AC_NEW               = .INPUT_KEY_AC_NEW,
	.AC_OPEN              = .INPUT_KEY_AC_OPEN,
	.AC_CLOSE             = .INPUT_KEY_AC_CLOSE,
	.AC_EXIT              = .INPUT_KEY_AC_EXIT,
	.AC_SAVE              = .INPUT_KEY_AC_SAVE,
	.AC_PRINT             = .INPUT_KEY_AC_PRINT,
	.AC_PROPERTIES        = .INPUT_KEY_AC_PROPERTIES,
	.AC_SEARCH            = .INPUT_KEY_AC_SEARCH,
	.AC_HOME              = .INPUT_KEY_AC_HOME,
	.AC_BACK              = .INPUT_KEY_AC_BACK,
	.AC_FORWARD           = .INPUT_KEY_AC_FORWARD,
	.AC_STOP              = .INPUT_KEY_AC_STOP,
	.AC_REFRESH           = .INPUT_KEY_AC_REFRESH,
	.AC_BOOKMARKS         = .INPUT_KEY_AC_BOOKMARKS,
	.SOFTLEFT             = .INPUT_KEY_SOFTLEFT,
	.SOFTRIGHT            = .INPUT_KEY_SOFTRIGHT,
	.CALL                 = .INPUT_KEY_CALL,
	.ENDCALL              = .INPUT_KEY_ENDCALL,
}

// in between deadzone used to be == 0
input_set_state :: proc(input: ^engine.GameInput, type: engine.InputType, state: f64) {
	// NOTE: this guard helps with the occasional "scan code unknown" e.g. power state
	// this will give back 0 and after standardising will give -4 which is out of bounds
	// hence it will crash
	if int(type) < int(min(engine.InputType)) || int(type) > int(max(engine.InputType)) do return

	if (state > 0.0 + DEADZONE && in_between_deadzone(input.state[type])) {
		input.pressed[type] = true
	} else if (in_between_deadzone(state) && input.state[type] > 0.0) {
		input.released[type] = true
	}
	input.state[type] = state
}

set_deadzone :: proc(dz: f64) {
	assert(dz >= 0, "Deadzone must be positive")
	DEADZONE = dz
}

get_deadzone :: proc() -> f64 {
	return DEADZONE
}

in_between_deadzone :: proc(state: f64) -> bool {
	return state <= DEADZONE && state >= -DEADZONE
}

input_reset :: proc(input: ^engine.GameInput) {
	mem.set(&input.released, 0, size_of(input.released))
	mem.set(&input.pressed, 0, size_of(input.released))

	// zero
	text_buffer_len = 0
	input.mouse_scroll_x = 0
	input.mouse_scroll_y = 0
}

update_input :: proc(input: ^engine.GameInput) {
	input_reset(input)

	evt: sdl.Event
	for (sdl.PollEvent(&evt)) {
		if (evt.type == sdl.EventType.QUIT) {
			input.app_exit_requested = true
			break
		} else if (evt.type == sdl.EventType.KEY_DOWN || evt.type == sdl.EventType.KEY_UP) {

			if evt.key.scancode > max(sdl.Scancode) do continue
			temp_mapping := sdl_key_mapping
			code, ok := temp_mapping[evt.key.scancode].?
			if !ok do continue
			state := (evt.type == sdl.EventType.KEY_DOWN) ? 1.0 : 0.0
			input_set_state(input, code, f64(state))
		} else if (evt.type == sdl.EventType.MOUSE_BUTTON_DOWN ||
			   evt.type == sdl.EventType.MOUSE_BUTTON_UP) {
			if evt.button.button >= len(sdl_mouse_mapping) do continue
			temp_mapping := sdl_mouse_mapping
			type := engine.InputType(temp_mapping[evt.button.button])
			state: f64 = (evt.type == sdl.EventType.MOUSE_BUTTON_DOWN) ? 1.0 : 0.0
			input_set_state(input, type, state)
		} else if (evt.type == sdl.EventType.MOUSE_MOTION) {
			input.mouse_x = f64(evt.motion.x)
			input.mouse_y = f64(evt.motion.y)
		} else if (evt.type == sdl.EventType.MOUSE_WHEEL) {
			input.mouse_scroll_x = f64(evt.wheel.x)
			input.mouse_scroll_y = f64(evt.wheel.y)
		} else if (evt.type == sdl.EventType.GAMEPAD_ADDED) {
			if (gamepad == nil) {
				gamepad = sdl.OpenGamepad(evt.gdevice.which)
				if (gamepad == nil) {
					logger(.ERROR, "SDL could not open gamepad: %s", sdl.GetError())
				}
			}
		} else if (evt.type == sdl.EventType.GAMEPAD_REMOVED) {
			if (gamepad != nil && sdl.GetGamepadID(gamepad) == evt.gdevice.which) {
				sdl.CloseGamepad(gamepad)
				gamepad = nil
			}

		} else if (evt.type == sdl.EventType.GAMEPAD_BUTTON_DOWN ||
			   evt.type == sdl.EventType.GAMEPAD_BUTTON_UP) {
			if (evt.gbutton.button < len(sdl_gamepad_mapping)) {
				temp_mapping := sdl_gamepad_mapping
				type := engine.InputType(temp_mapping[evt.gbutton.button])
				state: f64 = evt.type == sdl.EventType.GAMEPAD_BUTTON_DOWN ? 1.0 : 0.0
				input_set_state(input, type, state)
			}
		} else if (evt.type == sdl.EventType.GAMEPAD_AXIS_MOTION) {
			state: f64 = f64(evt.gaxis.value) / 32767.0
			temp_mapping := sdl_gamepad_axis_mapping
			code: int = temp_mapping[evt.gaxis.axis]
			input_set_state(input, engine.InputType(code), state)
			set_gamepad_axis_half(input, engine.InputType(code), state)
		} else if (evt.type == sdl.EventType.TEXT_INPUT) {
			// fill buffer
			n := len(evt.text.text)
			if text_buffer_len + n <= len(text_buffer) {
				fmt.bprint(text_buffer[text_buffer_len:], evt.text.text)
				text_buffer_len += n
			}} else if (evt.type == .WINDOW_MOVED) {
			window_position_x = evt.window.data1
			window_position_y = evt.window.data2
		}

	}
}

set_gamepad_axis_half :: proc(input: ^engine.GameInput, type: engine.InputType, state: f64) {

	#partial switch type {
	case engine.InputType.INPUT_GAMEPAD_AXIS_LEFTX:
		set_half_axis_state(
			input,
			state,
			engine.InputType.INPUT_GAMEPAD_AXIS_LEFTX_POS,
			engine.InputType.INPUT_GAMEPAD_AXIS_LEFTX_NEG,
		)
	case engine.InputType.INPUT_GAMEPAD_AXIS_LEFTY:
		set_half_axis_state(
			input,
			state,
			engine.InputType.INPUT_GAMEPAD_AXIS_LEFTY_POS,
			engine.InputType.INPUT_GAMEPAD_AXIS_LEFTY_NEG,
		)
	case engine.InputType.INPUT_GAMEPAD_AXIS_RIGHTX:
		set_half_axis_state(
			input,
			state,
			engine.InputType.INPUT_GAMEPAD_AXIS_RIGHTX_POS,
			engine.InputType.INPUT_GAMEPAD_AXIS_RIGHTX_NEG,
		)
	case engine.InputType.INPUT_GAMEPAD_AXIS_RIGHTY:
		set_half_axis_state(
			input,
			state,
			engine.InputType.INPUT_GAMEPAD_AXIS_RIGHTY_POS,
			engine.InputType.INPUT_GAMEPAD_AXIS_RIGHTY_NEG,
		)
	}
}

set_half_axis_state :: proc(
	input: ^engine.GameInput,
	state: f64,
	type_pos: engine.InputType,
	type_neg: engine.InputType,
) {
	input_set_state(input, type_pos, math.max(state, 0))
	input_set_state(input, type_neg, math.max(-state, 0))
}

gamepad_rumble :: proc(low_frequency_rumble: u16, high_frequency_rumble: u16, duration_ms: u32) {
	if gamepad == nil do return
	if !sdl.RumbleGamepad(gamepad, low_frequency_rumble, high_frequency_rumble, duration_ms) {
		logger(.ERROR, "SDL failed to rumble gamepad: %s", sdl.GetError())
	}
}

// audio
load_sound :: proc(
	data: ^u8,
	length: int,
	format, channels, freq: ^int,
	out_buffer: ^[^]u8,
	out_length: ^u32,
) -> bool {

	spec: sdl.AudioSpec
	io: ^sdl.IOStream = sdl.IOFromMem(data, uint(length))
	if (!sdl.LoadWAV_IO(io, true, &spec, out_buffer, out_length)) {
		logger(.ERROR, "SDL could not load wav data: %s", sdl.GetError())
		return false
	}

	format^ = int(spec.format)
	channels^ = int(spec.channels)
	freq^ = int(spec.freq)

	return true
}

free_mem :: proc(mem: rawptr) {
	sdl.free(mem)
}

destroy_all_sounds :: proc() {
	for s in 0 ..< stream_count {
		sdl.DestroyAudioStream(streams[s])
	}
	stream_count = 0
}

@(private)
get_stream_handle :: proc(handle: int) -> ^sdl.AudioStream {
	if handle < 0 || handle > MAX_CONCURRENT_AUDIO_STREAMS - 1 do return nil
	return streams[handle]
}

pause_sound :: proc(handle: int) -> bool {
	stream := get_stream_handle(handle)
	if stream == nil {
		return false
	}
	return sdl.PauseAudioStreamDevice(stream)
}

resume_sound :: proc(handle: int) -> bool {
	stream := get_stream_handle(handle)
	if stream == nil {
		return false
	}
	return sdl.ResumeAudioStreamDevice(stream)
}

set_sound_volume :: proc(handle: int, volume: f64) -> bool {
	stream := get_stream_handle(handle)
	if stream == nil {
		return false
	}
	return sdl.SetAudioStreamGain(stream, f32(volume))
}

@(private)
create_and_bind_stream :: proc(spec: ^sdl.AudioSpec) -> ^sdl.AudioStream {
	if (stream_count >= MAX_CONCURRENT_AUDIO_STREAMS) {
		logger(.ERROR, "SDL could not play sound: all audio streams in use")
		return nil
	}

	new_stream := sdl.CreateAudioStream(spec, nil)
	if new_stream == nil {
		logger(.ERROR, "SDL could not create new stream: %s", sdl.GetError())
		return nil
	}

	if !sdl.BindAudioStream(audio_device, new_stream) {
		logger(.ERROR, "SDL could not create new stream: %s", sdl.GetError())
		return nil
	}
	return new_stream
}

// set existing audio stream
set_audio_stream :: proc(stream: ^sdl.AudioStream, data: rawptr, length: int, volume: f64) {
	if !sdl.SetAudioStreamGain(stream, f32(volume)) {
		logger(.ERROR, "SDL could not set audio stream grain: %s", sdl.GetError())
	}
	if !sdl.PutAudioStreamData(stream, data, i32(length)) {
		logger(.ERROR, "SDL could not put audio stream data: %s", sdl.GetError())
	}
}


play_sound :: proc(format, channels, freq: int, data: ^u8, length: int, volume: f64) -> int {
	spec: sdl.AudioSpec = {
		format   = sdl.AudioFormat(format),
		channels = i32(channels),
		freq     = i32(freq),
	}

	free_stream: ^sdl.AudioStream
	handle := -1

	for i in 0 ..< stream_count {
		stream := streams[i]
		if (stream != nil && sdl.GetAudioStreamAvailable(stream) == 0) {
			stream_spec: sdl.AudioSpec
			sdl.GetAudioStreamFormat(stream, &stream_spec, nil)
			if stream_spec == spec {
				free_stream = stream
				handle = i
				break
			}
		}
	}

	new_stream: ^sdl.AudioStream
	if free_stream != nil {
		new_stream = free_stream
	} else {
		new_stream = create_and_bind_stream(&spec)
		if new_stream == nil {
			return -1
		}

		streams[stream_count] = new_stream
		handle = stream_count
		stream_count += 1
	}
	set_audio_stream(new_stream, data, length, volume)
	return handle
}

is_sound_playing :: proc(handle: int) -> bool {
	if (handle < 0) {
		return false
	}

	stream: ^sdl.AudioStream = streams[handle]
	if (stream == nil) {
		return false
	}

	return sdl.GetAudioStreamAvailable(stream) != 0
}

// fonts

GLYPH_FIRST :: 32
GLYPH_LAST :: 126

@(private)
Glyph :: struct {
	src:     engine.Rect,
	advance: int,
}

@(private)
FontAtlas :: struct {
	texture_handle: int,
	font:           ^ttf.Font,
	line_skip:      int,
	height:         int,
	glyphs:         [GLYPH_LAST - GLYPH_FIRST + 1]Glyph,
}

load_font_from_path :: proc(path: string, size: f32) -> int {
	cpath := strings.clone_to_cstring(path)
	defer delete(cpath)
	font := ttf.OpenFont(cpath, size)
	if font == nil {
		logger(.ERROR, "SDL could not load font: %s", sdl.GetError())
		return -1
	}

	font_atlas := _create_font_atlas(font)
	append(&fonts, font_atlas)
	return len(fonts) - 1
}

@(private)
_create_font_atlas :: proc(font: ^ttf.Font) -> FontAtlas {

	SIZE :: 512

	atlas := sdl.CreateSurface(SIZE, SIZE, sdl.PixelFormat.RGBA32)
	defer sdl.DestroySurface(atlas)

	font_atlas: FontAtlas
	font_atlas.line_skip = int(ttf.GetFontLineSkip(font))
	font_atlas.height = int(ttf.GetFontHeight(font))
	font_atlas.font = font

	x: int
	y: int
	row_h: int
	for ch in GLYPH_FIRST ..= GLYPH_LAST {
		glyph := ttf.RenderGlyph_Blended(font, u32(ch), {255, 255, 255, 255})
		if glyph == nil {
			logger(.ERROR, "Failed to create glyph %d: Error: %s", ch, sdl.GetError())
			continue
		}
		defer sdl.DestroySurface(glyph)

		if x + int(glyph.w) > SIZE {
			x = 0
			y += row_h + 1
			row_h = 0
		}
		sdl.SetSurfaceBlendMode(glyph, sdl.BLENDMODE_NONE)
		dst := sdl.Rect{i32(x), i32(y), glyph.w, glyph.h}
		sdl.BlitSurface(glyph, nil, atlas, &dst)

		adv: i32
		ttf.GetGlyphMetrics(font, u32(ch), nil, nil, nil, nil, &adv)
		font_atlas.glyphs[ch - GLYPH_FIRST] = {
			engine.rect(f64(x), f64(y), f64(glyph.w), f64(glyph.h)),
			int(adv),
		}

		x += int(glyph.w) + 1
		row_h = math.max(row_h, int(glyph.h))
	}
	font_atlas.texture_handle = create_texture(SIZE, SIZE, 4, 4, cast(^u32)atlas.pixels)
	return font_atlas
}

load_font_from_mem :: proc(data: []u8, size: f32) -> int {
	io := sdl.IOFromConstMem(&data[0], len(data))
	if io == nil {
		logger(.ERROR, "Failed to create io stream")
		return -1
	}

	font := ttf.OpenFontIO(io, true, size)
	if font == nil {
		logger(.ERROR, "SDL could not load font: %s", sdl.GetError())
		return -1
	}
	logger(.DEBUG, "Loaded debug font successfully")
	atlas := _create_font_atlas(font)
	append(&fonts, atlas)
	return len(fonts) - 1
}

@(private)
camera_translation_position :: proc(x, y, width, height, scale: f64) -> (f64, f64, f64, f32) {
	if render_cam == nil do return x, y, scale, 0
	pos := engine.camera_world_to_screen(render_cam, engine.vector2(x, y))
	zoom := render_cam.zoom * scale
	half_w, half_h := width * zoom / 2, height * zoom / 2

	rotation := render_cam.rotation + render_cam.trauma_angle
	sin, cos := math.sincos(rotation)
	pos.x += half_w * (cos - 1) - half_h * sin
	pos.y += half_w * sin + half_h * (cos - 1)
	// NOTE: position needs to be rounded to nearest int otherwise
	// we have sub pixel rendering of textures -> little gaps/flashing
	return math.round(pos.x), math.round(pos.y), zoom, f32(rotation)
}


// TODO: platform logger wrapper
// should wrap the sdl logger so that all logging is
// consistent

/*
   Platform Logger
*/


// text input
start_text_input :: proc() {
	if !sdl.StartTextInput(window) {
		logger(.ERROR, "failed to start text input: %s", sdl.GetError())
	}
}

stop_text_input :: proc() {
	if !sdl.StopTextInput(window) {
		logger(.ERROR, "failed to stop text input: %s", sdl.GetError())
	}
}

get_text_input_buffer :: proc() -> ([64]u8, int) {
	return text_buffer, text_buffer_len
}

// Platform Storage
platform_storage_init :: proc() {
	platform_storage = new(PlatformStorage, context.allocator)
	platform_storage.title = sdl.OpenTitleStorage(nil, 0)
	if (platform_storage.title == nil) {
		logger(.ERROR, "Title storage could not be opened: %s", sdl.GetError())
		panic("initialisation error: failed to open title storage")
	}
	for !sdl.StorageReady(platform_storage.title) do sdl.Delay(1)
}


platform_storage_destroy :: proc() {
	ok := sdl.CloseStorage(platform_storage.title)
	if !ok {
		logger(.ERROR, "failed to close storage %s", sdl.GetError())
	}
	platform_storage_destroy_writer()
	free(platform_storage)
}


platform_storage_init_writer :: proc(storage: engine.Storage) -> bool {
	ensure(platform_config.org != nil)
	ensure(platform_config.app != nil)

	switch storage {
	case .FILE:
		platform_storage.writable = sdl.OpenFileStorage(".")
	case .USER:
		platform_storage.writable = sdl.OpenUserStorage(
			platform_config.org,
			platform_config.app,
			0,
		)
	}
	if (platform_storage.writable == nil) {
		logger(.ERROR, "Writing storage could not be opened: %s", sdl.GetError())
		return false
	}
	for !sdl.StorageReady(platform_storage.writable) do sdl.Delay(1)
	return true
}

platform_storage_destroy_writer :: proc() {
	if platform_storage.writable == nil do return
	ok2 := sdl.CloseStorage(platform_storage.writable)
	if (!ok2) {
		logger(.ERROR, "failed to close storage %s", sdl.GetError())
	}
	platform_storage.writable = nil
}

@(private)
priorities_to_sdl :: proc(level: engine.LoggerLevels) -> sdl.LogPriority {
	#partial switch level {
	case .TRACE:
		return sdl.LogPriority.TRACE
	case .VERBOSE:
		return sdl.LogPriority.VERBOSE
	case .DEBUG:
		return sdl.LogPriority.DEBUG
	case .INFO:
		return sdl.LogPriority.INFO
	case .WARN:
		return sdl.LogPriority.WARN
	case .ERROR:
		return sdl.LogPriority.ERROR
	case .CRITICAL:
		return sdl.LogPriority.CRITICAL
	case:
		return sdl.LogPriority.INVALID
	}
}

// -- Logger -- //

// load shaders
basic_vert_src := #load("../../shaders/source/basic.vert.glsl")
basic_frag_src := #load("../../shaders/source/basic.frag.glsl")

init_logger :: proc(level: engine.LoggerLevels) {
	sdl.SetLogPriorities(priorities_to_sdl(level))
}

logger :: proc(level: engine.LoggerLevels, msg: string, args: ..any) {
	message := fmt.tprintf(msg, ..args)
	b := strings.builder_make(context.temp_allocator)
	strings.write_string(&b, "BENTO ")
	strings.write_string(&b, message)
	sdl.LogMessage(
		cast(i32)sdl.LogCategory.CUSTOM,
		priorities_to_sdl(level),
		strings.to_cstring(&b),
	)
}

@(private)
GLColor :: struct {
	r, g, b, a: f32,
}

@(private)
engine_color_to_gl_color :: #force_inline proc(color: engine.Color) -> GLColor {
	return GLColor {
		r = f32(color.r) / f32(255),
		g = f32(color.g) / f32(255),
		b = f32(color.b) / f32(255),
		a = f32(color.a) / f32(255),
	}
}

// -- Renderer -- //

MAX_TRIANGLES :: 1048
MAX_VERTICES :: MAX_TRIANGLES * 3

RendererTexture :: struct {
	target:   u32,
	width:    int,
	height:   int,
	channels: int,
	bpp:      int,
}

RendererVertex :: struct {
	position: glsl.vec4,
	color:    glsl.vec4,
	uv:       glsl.vec2,
}

ShaderProgramPipeline :: struct {
	pipeline:                u32,
	vertex_shader_program:   u32,
	fragment_shader_program: u32,
}

Renderer :: struct {
	vao:                 u32,
	vbo:                 u32,
	shader_program:      ShaderProgramPipeline,
	projection:          glsl.mat4,
	projection_location: i32,
	current_texture:     u32,
	vertices_data:       [MAX_VERTICES]RendererVertex,
	vertices_count:      int,
}

renderer_init :: proc() -> ^Renderer {

	// create renderer
	r := new(Renderer)

	// create vertex array buffer
	gl.CreateVertexArrays(1, &r.vao)

	// create vertex buffer object
	gl.CreateBuffers(1, &r.vbo)
	gl.NamedBufferStorage(
		r.vbo,
		size_of(RendererVertex) * MAX_VERTICES,
		nil,
		gl.DYNAMIC_STORAGE_BIT,
	)

	// bind vertex buffer object to vertex array
	gl.VertexArrayVertexBuffer(r.vao, 0, r.vbo, 0, size_of(RendererVertex))


	// enable vertex
	gl.EnableVertexArrayAttrib(r.vao, 0)
	gl.EnableVertexArrayAttrib(r.vao, 1)
	gl.EnableVertexArrayAttrib(r.vao, 2)


	// position attribute
	gl.VertexArrayAttribFormat(
		r.vao,
		0,
		4,
		gl.FLOAT,
		gl.FALSE,
		cast(u32)offset_of(RendererVertex, position),
	)

	// color attribute
	gl.VertexArrayAttribFormat(
		r.vao,
		1,
		4,
		gl.FLOAT,
		gl.FALSE,
		cast(u32)offset_of(RendererVertex, color),
	)

	// uv attribute
	gl.VertexArrayAttribFormat(
		r.vao,
		2,
		2,
		gl.FLOAT,
		gl.FALSE,
		cast(u32)offset_of(RendererVertex, uv),
	)

	// bind vertex attributes
	gl.VertexArrayAttribBinding(r.vao, 0, 0)
	gl.VertexArrayAttribBinding(r.vao, 1, 0)
	gl.VertexArrayAttribBinding(r.vao, 2, 0)

	renderer_set_projection(r, f64(screen_width), f64(screen_height))

	gl.LineWidth(window_density)

	// create shader program
	vert_src := cstring(&basic_vert_src[0])
	frag_src := cstring(&basic_frag_src[0])

	ok: bool
	r.shader_program.vertex_shader_program, ok = create_shader_program(gl.VERTEX_SHADER, &vert_src)
	if !ok {
		panic("Failed to create basic vertex shader")
	}

	r.shader_program.fragment_shader_program, ok = create_shader_program(
		gl.FRAGMENT_SHADER,
		&frag_src,
	)
	if !ok {
		panic("Failed to create basic fragment shader")
	}

	gl.CreateProgramPipelines(1, &r.shader_program.pipeline)

	gl.UseProgramStages(
		r.shader_program.pipeline,
		gl.VERTEX_SHADER_BIT,
		r.shader_program.vertex_shader_program,
	)
	gl.UseProgramStages(
		r.shader_program.pipeline,
		gl.FRAGMENT_SHADER_BIT,
		r.shader_program.fragment_shader_program,
	)

	gl.BindProgramPipeline(r.shader_program.pipeline)

	gl.Enable(gl.BLEND)
	_apply_blend_mode(.ALPHA)


	r.projection_location = gl.GetUniformLocation(
		r.shader_program.vertex_shader_program,
		"vProjection",
	)
	if r.projection_location < 0 {
		logger(.ERROR, "Failed to find location")
		return r
	}

	return r
}

set_blend_mode :: proc(mode: engine.BlendMode) {
	renderer_flush(renderer)
	_apply_blend_mode(mode)
}

@(private)
_apply_blend_mode :: proc(mode: engine.BlendMode) {
	switch mode {
	case .ALPHA:
		gl.BlendFuncSeparate(gl.SRC_ALPHA, gl.ONE_MINUS_SRC_ALPHA, gl.ONE, gl.ONE_MINUS_SRC_ALPHA)
	case .ADD:
		gl.BlendFuncSeparate(gl.SRC_ALPHA, gl.ONE, gl.ZERO, gl.ONE)
	case .MULTIPLY:
		gl.BlendFuncSeparate(gl.DST_COLOR, gl.ONE, gl.ZERO, gl.ONE)
	}
}

renderer_set_projection :: proc(r: ^Renderer, width: f64, height: f64) {
	r.projection = glsl.mat4Ortho3d(0, f32(width), f32(height), 0, -1, 1)
}

renderer_push_vertex :: proc(r: ^Renderer, position: glsl.vec4, color: glsl.vec4, uv: glsl.vec2) {
	count := r.vertices_count
	if count + 1 > MAX_VERTICES {
		logger(
			.ERROR,
			"Reached maximum triangle count of %d, current count of %s",
			MAX_TRIANGLES,
			count,
		)
		return
	}

	renderer.vertices_data[count].position = position
	renderer.vertices_data[count].color = color
	renderer.vertices_data[count].uv = uv
	r.vertices_count += 1
}

// NOTE: need to add pivot and rotation
renderer_get_transformation_matrix :: proc(
	r: Renderer,
	x, y, width, height, scale: f64,
	rotation: f32 = 0,
	flip_x := false,
	flip_y := false,
	stretch_x: f64 = 0,
	stretch_y: f64 = 0,
) -> glsl.mat4 {

	return(
		r.projection *
		renderer_get_model_matrix(
			r,
			x,
			y,
			width,
			height,
			scale,
			rotation,
			flip_x,
			flip_y,
			stretch_x,
			stretch_y,
		) \
	)
}

renderer_get_model_matrix :: proc(
	r: Renderer,
	x, y, width, height, scale: f64,
	rotation: f32 = 0,
	flip_x := false,
	flip_y := false,
	stretch_x: f64 = 0,
	stretch_y: f64 = 0,
) -> glsl.mat4 {

	_flip_x := 1 if !flip_x else -1
	_flip_y := 1 if !flip_y else -1

	_flip_x_offset := (width) * scale if flip_x else 0
	_flip_y_offset := (height) * scale if flip_y else 0

	// translate first to origin
	translate_1 := glsl.mat4Translate(
		{
			math.round_f32(f32(x + (width * scale / 2)) * window_density) / window_density,
			math.round_f32(f32(y + (height * scale / 2)) * window_density) / window_density,
			0,
		},
	)
	// rotate around origin
	rotation := glsl.mat4Rotate({0, 0, 1}, rotation)
	// translate to top left as position
	translate_2 := glsl.mat4Translate(
		{
			f32(-(width * scale / 2)) + f32(_flip_x_offset),
			f32(-(height * scale / 2)) + f32(_flip_y_offset),
			0,
		},
	)
	// scale
	scale_matrix := glsl.mat4Scale(
		{
			f32((width + stretch_x) * scale) * f32(_flip_x),
			f32((height + stretch_y) * scale) * f32(_flip_y),
			1,
		},
	)
	return translate_1 * rotation * translate_2 * scale_matrix
}

renderer_flush :: proc(r: ^Renderer) {
	if r.vertices_count == 0 do return
	defer renderer_clear_vertices(r)
	gl.BindTextureUnit(0, r.current_texture)
	gl.ProgramUniformMatrix4fv(
		renderer.shader_program.vertex_shader_program,
		renderer.projection_location,
		1,
		gl.FALSE,
		&r.projection[0][0],
	)
	gl.BindVertexArray(renderer.vao)
	gl.BindBuffer(gl.ARRAY_BUFFER, renderer.vbo)
	gl.BufferSubData(
		gl.ARRAY_BUFFER,
		0,
		renderer.vertices_count * size_of(RendererVertex),
		&renderer.vertices_data,
	)
	gl.DrawArrays(gl.TRIANGLES, 0, i32(renderer.vertices_count))
}

renderer_clear_vertices :: proc(r: ^Renderer) {
	r.vertices_count = 0
}

renderer_destroy :: proc(renderer: ^Renderer) {
	destroy_shader_program(&renderer.shader_program)
	gl.DeleteVertexArrays(1, &renderer.vao)
	gl.DeleteBuffers(1, &renderer.vbo)
	free(renderer)
}

// -- Shader Program -- //

MAX_USER_SHADERS :: 16
user_shaders: [MAX_USER_SHADERS]u32
user_shader_count: int

@(private)
create_shader_program :: proc(type: u32, shader_source: ^cstring) -> (u32, bool) {
	shader: u32
	shader = gl.CreateShaderProgramv(type, 1, shader_source)
	gl.ProgramParameteri(shader, gl.PROGRAM_SEPARABLE, i32(gl.TRUE))
	ok: i32
	gl.GetProgramiv(shader, gl.LINK_STATUS, &ok)
	if ok == 0 {
		log: i32
		gl.GetProgramiv(shader, gl.INFO_LOG_LENGTH, &log)
		buf := make([]u8, log, context.temp_allocator)
		gl.GetProgramInfoLog(shader, log, &log, raw_data(buf))
		logger(.ERROR, "Failed to link shader program: %s", buf)
		return 0, false
	}
	return shader, true
}

shader_send :: proc(handle: int, name: string, value: engine.ShaderValue) {
	if handle < 0 || handle > MAX_USER_SHADERS - 1 do return
	renderer_flush(renderer)
	program := user_shaders[handle]
	loc := gl.GetUniformLocation(program, strings.clone_to_cstring(name, context.temp_allocator))
	v := value
	switch &x in v {
	case f32:
		gl.ProgramUniform1f(program, loc, x)
	case i32:
		gl.ProgramUniform1i(program, loc, x)
	case [2]f32:
		gl.ProgramUniform2fv(program, loc, 1, &x[0])
	case [3]f32:
		gl.ProgramUniform3fv(program, loc, 1, &x[0])
	case [4]f32:
		gl.ProgramUniform4fv(program, loc, 1, &x[0])
	}
}

destroy_shader_program :: proc(shader_program: ^ShaderProgramPipeline) {
	gl.DeleteProgram(shader_program.vertex_shader_program)
	gl.DeleteProgram(shader_program.fragment_shader_program)
	gl.DeleteProgramPipelines(1, &shader_program.pipeline)
}

create_fragment_shader :: proc(shader_source: ^cstring) -> int {
	if user_shader_count > MAX_USER_SHADERS - 1 {
		logger(.ERROR, "Max shaders reached")
		return -1
	}

	shader, ok := create_shader_program(gl.FRAGMENT_SHADER, shader_source)
	if !ok {
		return -1
	}

	user_shaders[user_shader_count] = shader
	user_shader_count += 1
	return user_shader_count - 1
}

attach_shader_program :: proc(handle: int) {
	renderer_flush(renderer)
	if handle > MAX_USER_SHADERS - 1 || handle < 0 do return
	program := user_shaders[handle]
	gl.UseProgramStages(renderer.shader_program.pipeline, gl.FRAGMENT_SHADER_BIT, program)
}

detach_shader_program :: proc() {
	renderer_flush(renderer)
	gl.UseProgramStages(
		renderer.shader_program.pipeline,
		gl.FRAGMENT_SHADER_BIT,
		renderer.shader_program.fragment_shader_program,
	)
}

destroy_fragment_shaders :: proc() {
	for i in 0 ..< user_shader_count {
		gl.DeleteProgram(user_shaders[i])
	}
}


// -- Frame Buffer -- //

// I might want to change this later to a frame buffer stack
// meaning that i can push and pop the stack with multiple
// canvases, but this means now i can do post processing.
FrameBufferObject :: struct {
	buffer:         u32,
	width:          int,
	height:         int,
	texture_handle: int,
	allocator:      mem.Allocator,
}

MAX_CANVAS :: 16
canvas_array: [MAX_CANVAS]^FrameBufferObject
canvas_count: int

create_canvas :: proc() -> int {
	if canvas_count > MAX_CANVAS - 1 {
		logger(.ERROR, "Failed to create canvas, max canvas reached")
		return -1
	}
	canvas_array[canvas_count] = _create_framebufferobject(window_width, window_height)
	canvas_count += 1
	return canvas_count - 1
}

@(private)
get_canvas :: proc(canvas: int) -> ^FrameBufferObject {
	if canvas < 0 || canvas > canvas_count {
		// we want to return the default canvas, if -1 is used.
		if canvas != -1 {
			logger(
				.ERROR,
				"Failed to get canvas, out of bounds. Returning default canvas: want %d bound: %d",
				canvas,
				canvas_count,
			)
		}
		return canvas_array[default_canvas]
	}
	return canvas_array[canvas]
}

present_canvas :: proc(
	position: engine.Vector2,
	scale: f64,
	rotation: f64,
	pivot: engine.Vector2,
	canvas_handle: int,
	color: engine.Color,
	flip_x, flip_y: bool,
	stretch_x, stretch_y: int,
) {
	c := get_canvas(canvas_handle)
	draw_sprite(
		position,
		scale / f64(window_density),
		rotation,
		pivot,
		c.texture_handle,
		engine.rect(0, 0, f64(c.width), f64(c.height)),
		color,
		flip_x,
		flip_y,
		int(f64(stretch_x) * f64(window_density)),
		int(f64(stretch_y) * f64(window_density)),
	)
}


destroy_all_canvas :: proc() {
	for i in 0 ..< canvas_count {
		destroy_framebufferobject(canvas_array[i])
	}
}

attach_canvas :: proc(canvas: int) {
	renderer_flush(renderer)
	c := get_canvas(canvas)
	attach_framebufferobject(c)
}

detach_canvas :: proc() {
	attach_canvas(default_canvas)
}


_create_framebufferobject :: proc(
	width, height: int,
	allocator := context.allocator,
) -> ^FrameBufferObject {

	// create struct
	fbo := new(FrameBufferObject, allocator)
	fbo.allocator = allocator

	fbo.texture_handle = create_texture(width, height, 4, 0, nil)
	texture_data := get_texture(fbo.texture_handle)

	fbo.width = width
	fbo.height = height

	// create frame buffers
	gl.CreateFramebuffers(1, &fbo.buffer)
	gl.NamedFramebufferTexture(fbo.buffer, gl.COLOR_ATTACHMENT0, texture_data.target, 0)

	return fbo
}

destroy_framebufferobject :: proc(fbo: ^FrameBufferObject) {
	allocator := fbo.allocator
	gl.DeleteFramebuffers(1, &fbo.buffer)
	free(fbo, allocator)
}

attach_framebufferobject :: proc(fbo: ^FrameBufferObject) {
	// bind
	gl.BindFramebuffer(gl.DRAW_FRAMEBUFFER, fbo.buffer)
}

detach_framebufferobject :: proc() {
	renderer_flush(renderer)
	// push to screen buffer
	gl.BindFramebuffer(gl.DRAW_FRAMEBUFFER, 0)
}

present_framebufferobject :: proc(fbo: ^FrameBufferObject) {
	draw_sprite(
		engine.vector2(0, 0),
		1 / f64(window_density),
		0,
		engine.vector2(0, 0),
		fbo.texture_handle,
		engine.rect(0, 0, f64(window_width), f64(window_height)),
		engine.WHITE,
		false,
		true,
		0,
		0,
	)
}

// -- Window Icon -- //


set_window_icon_from_path :: proc(path: string) {
	cpath := strings.clone_to_cstring(path, context.temp_allocator)
	img, err := engine.load_image(cpath, context.temp_allocator)
	if err != nil {
		logger(.ERROR, engine.fmt_error(err, context.temp_allocator))
		return
	}
	icon := sdl.CreateSurfaceFrom(
		i32(img.width),
		i32(img.height),
		.RGBA32,
		img.data,
		i32(img.width * img.bpp),
	)
	defer sdl.DestroySurface(icon)
	if !sdl.SetWindowIcon(window, icon) {
		logger(.ERROR, "Failed to set icon")
	}
}

set_window_icon_from_texture :: proc(texture_handle: int, src: engine.Rect, color: engine.Color) {
	surface := _blit_texture_to_surface(texture_handle, src, color)
	defer sdl.DestroySurface(surface)
	if surface == nil {
		return
	}
	if !sdl.SetWindowIcon(window, surface) {
		logger(.ERROR, "Failed to set icon")
	}
}

// -- Cursors -- //

MAX_CURSORS :: 16
cursors: [MAX_CURSORS]^sdl.Cursor
cursor_count: int

@(private)
_texture_to_surface :: proc(handle: int) -> ^sdl.Surface {
	texture := get_texture(handle)
	pixels := make([]u8, texture.width * texture.height * texture.bpp, context.temp_allocator)
	gl.GetTextureImage(
		texture.target,
		0,
		gl.RGBA,
		gl.UNSIGNED_BYTE,
		i32(texture.width * texture.height * texture.bpp),
		&pixels[0],
	)
	raw_surface := sdl.CreateSurfaceFrom(
		i32(texture.width),
		i32(texture.height),
		sdl.PixelFormat.RGBA32,
		&pixels[0],
		i32(int(texture.width) * texture.bpp),
	)
	return raw_surface
}


@(private)
_blit_texture_to_surface :: proc(
	handle: int,
	src: engine.Rect,
	color: engine.Color = {255, 255, 255, 255},
) -> ^sdl.Surface {

	src_surface := _texture_to_surface(handle)
	defer sdl.DestroySurface(src_surface)

	blit_surface := sdl.CreateSurface(i32(src.width), i32(src.height), sdl.PixelFormat.RGBA32)

	src_blit := sdl.Rect{i32(src.x), i32(src.y), i32(src.width), i32(src.height)}
	dst_blit := sdl.Rect{0, 0, i32(src.width), i32(src.height)}

	if !sdl.SetSurfaceColorMod(src_surface, color.r, color.g, color.b) {
		logger(.ERROR, "Failed to color mod surface: %s", sdl.GetError())
	}

	if !sdl.BlitSurface(src_surface, &src_blit, blit_surface, &dst_blit) {
		logger(.ERROR, "Failed to blit surface: %s", sdl.GetError())
		return nil
	}


	return blit_surface
}


@(private)
_push_cursor :: proc(cursor: ^sdl.Cursor) -> int {
	if cursor_count > MAX_CANVAS - 1 {
		logger(.ERROR, "Cursor buffer full, consider increasing buffer size")
		return -1
	}

	cursors[cursor_count] = cursor
	cursor_count += 1
	return cursor_count - 1
}

// note hot_x and hot_y will be relative to the src rect
create_cursor :: proc(
	texture_handle: int,
	src: engine.Rect,
	hot_x: int,
	hot_y: int,
	scale_mode := engine.ScaleMode.LINEAR,
) -> int {

	blit_surface := _blit_texture_to_surface(texture_handle, src)
	defer sdl.DestroySurface(blit_surface)

	sdl_scale_mode: sdl.ScaleMode
	switch scale_mode {
	case .NEAREST:
		sdl_scale_mode = .NEAREST
	case .LINEAR:
		sdl_scale_mode = .NEAREST
	case .PIXELART:
		sdl_scale_mode = .PIXELART
	}

	scaled_cursor := sdl.ScaleSurface(blit_surface, blit_surface.w, blit_surface.h, sdl_scale_mode)
	defer sdl.DestroySurface(scaled_cursor)

	cursor := sdl.CreateColorCursor(scaled_cursor, i32(hot_x), i32(hot_y))
	if cursor == nil {
		logger(.ERROR, "Failed to create cursor: %s", sdl.GetError())
		return -1
	}
	return _push_cursor(cursor)
}

create_animated_cursor :: proc(
	texture_handle: int,
	start_frame: engine.Rect,
	frames: int,
	duration: int,
	hot_x: int,
	hot_y: int,
) -> int {

	frame_buffer := make([^]sdl.CursorFrameInfo, frames, context.temp_allocator)

	src_rect := start_frame
	for i in 0 ..< frames {
		surface := _blit_texture_to_surface(texture_handle, src_rect)
		frame_buffer[i] = sdl.CursorFrameInfo {
			surface  = surface,
			duration = u32(duration),
		}
		src_rect.x += src_rect.width
	}

	// destroy surfaces
	defer {
		for i in 0 ..< frames {
			sdl.DestroySurface(frame_buffer[i].surface)
		}
	}

	cursor := sdl.CreateAnimatedCursor(frame_buffer, i32(frames), i32(hot_x), i32(hot_y))
	return _push_cursor(cursor)
}

set_cursor :: proc(cursor_handle: int) {
	if cursor_handle == -1 do return
	cursor := cursors[cursor_handle]
	if !sdl.SetCursor(cursor) {
		logger(.ERROR, "Failed to set cursor: %s", sdl.GetError())
	}
}

destroy_all_cursors :: proc() {
	for i in 0 ..< cursor_count {
		cursor := cursors[i]
		sdl.DestroyCursor(cursor)
	}
}


// -- Window -- //

window_position_x: c.int
window_position_y: c.int

window_titlebar_height: int

set_window_position :: proc(x: int, y: int) {
	if !sdl.SetWindowPosition(window, i32(x), i32(y)) {
		logger(.ERROR, "Failed to set window position: %s", sdl.GetError())
	}
}

get_window_position :: proc() -> (int, int) {
	if !sdl.GetWindowPosition(window, &window_position_x, &window_position_y) {
		logger(.ERROR, "Failed to get window position")
	}
	return int(window_position_x), int(window_position_y)
}


window_callback :: proc "c" (
	window: ^sdl.Window,
	point: ^sdl.Point,
	data: rawptr,
) -> sdl.HitTestResult {
	if int(point.y) < window_titlebar_height do return .DRAGGABLE
	return .NORMAL
}


set_window_hit_test :: proc(titlebar_height: int) {
	if titlebar_height < 0 {
		sdl.SetWindowHitTest(window, nil, nil)
		return
	}
	window_titlebar_height = titlebar_height
	sdl.SetWindowHitTest(window, window_callback, nil)
}

minimize_window :: proc() {
	if !sdl.MinimizeWindow(window) {
		logger(.ERROR, "Failed to minimize window: %s", sdl.GetError())
	}
}

screenshot :: proc(x, y, width, height, bpp: int, allocator := context.allocator) -> []u8 {
	data := make([]u8, width * height * bpp, allocator)
	gl.ReadPixels(i32(x), i32(y), i32(width), i32(height), gl.RGBA, gl.UNSIGNED_BYTE, &data[0])
	return data
}


@(private)
_engine_image_to_surface :: proc(image: ^engine.Image) -> ^sdl.Surface {
	raw_surface := sdl.CreateSurfaceFrom(
		i32(image.width),
		i32(image.height),
		sdl.PixelFormat.RGBA32,
		image.data,
		i32(int(image.width) * image.bpp),
	)
	return raw_surface
}


save_image :: proc(image: ^engine.Image, path: string) -> bool {
	surface := _engine_image_to_surface(image)
	defer sdl.DestroySurface(surface)
	if surface == nil {
		logger(.ERROR, "Failed to save image %s", sdl.GetError())
		return false
	}

	if !sdl.FlipSurface(surface, .VERTICAL) {
		logger(.ERROR, "Failed to flip surface: %s", sdl.GetError())
	}

	cpath := strings.clone_to_cstring(path, context.temp_allocator)
	ok := sdl_image.Save(surface, cpath)
	if !ok {
		logger(.ERROR, "Failed to save image %s", sdl.GetError())
	}
	return ok
}
