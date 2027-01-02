package frag_shader

import "bento:engine"
import "bento:execute"

// -- Globals -- //


// Game state that will hold relevant global data
// for the life of the game
state: ^engine.GameState

screen_width: int // width of the screen in pixels
screen_height: int // height of the screen in pixels

texture_handle: int // handle to the cauldron.png texture
animation: ^engine.Animation // holds animation state

canvas: int
shader: int

texture_w :: 303
texture_h :: 240

// -- Main Loop -- //

main :: proc() {
	// main proc, set game function pointers
	platform_config := engine.PlatformConfig {
		title         = "frag_shader",
		window_width  = 800,
		window_height = 600,
		scale_mode    = .NEAREST,
		logging_level = .VERBOSE,
	}

	game_data := execute.Game {
		platform_config = platform_config,
		game_init       = init,
		game_update     = update,
		game_render     = render,
		game_shutdown   = shutdown,
	}

	// start main loop
	execute.engine_run(&game_data)
}


// -- Game Functions -- //

init :: proc(platform: ^engine.Platform) {

	// create new instance of gamestate
	err: engine.Error
	state, err = engine.game_state_new(platform)
	if err != nil {
		panic(engine.fmt_error(err, context.temp_allocator))
	}

	// fill in screen_width and height
	screen_width, screen_height = state.platform.get_window_size()

	// get texture handle
	texture_handle, err = engine.load_texture("examples/frag_shader/deaths-flowershop-small.png")
	if err != nil {
		panic("failed to load texture")
	}

	shader = engine.load_shader("examples/frag_shader/frag.glsl")
	canvas = platform.create_canvas()

	// init animation state
	animation = engine.animation_new(texture_w, texture_h)
	engine.animation_add(animation, "idle", 0, 0, 54, 0.1, true)
	engine.animation_switch(animation, "idle")
}

update :: proc(input: ^engine.GameInput, dt: f64) -> bool {
	engine.animation_update(animation, dt)
	return true
}

render :: proc() {
	engine.attach_canvas(canvas)

	// flush screen with a blank color
	engine.clear_screen(engine.WHITE)

	// postion centering the sprite based on scale
	scale: f64 = 2
	pos := engine.vector2(
		f64(screen_width) / 2 - 0.5 * texture_w * scale,
		f64(screen_height) / 2 - 0.5 * texture_h * scale,
	)

	current_frame := engine.animation_get_current_frame_dimensions(animation)

	engine.draw_sprite(
		pos,
		scale,
		0,
		engine.vector2(0, 0),
		texture_handle,
		current_frame,
		engine.WHITE,
		false,
		false,
	)

	engine.detach_canvas()

	engine.attach_shader(shader)

	engine.present_canvas(
		{0, 0},
		1,
		0,
		{0, 0},
		canvas,
		engine.WHITE,
		false,
		true,
		0,
		0,
	)

	engine.detach_shader()
}

shutdown :: proc() {

	// free animation
	engine.animation_destroy(animation)

	// free state
	engine.game_state_destroy(state)
}
