package camera_shake

import "bento:engine"
import "bento:execute"
import "core:math"

// -- Globals -- //


// Game state that will hold relevant global data
// for the life of the game
state: ^engine.GameState

screen_width: int // width of the screen in pixels
screen_height: int // height of the screen in pixels

camera: ^engine.Camera2D

// -- Main Loop -- //

main :: proc() {
	// main proc, set game function pointers
	platform_config := engine.PlatformConfig {
		title         = "camera shake",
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

	camera = engine.camera_init(
		0,
		0,
		f64(screen_width / 2),
		f64(screen_height / 2),
		0,
		1,
		engine.LerpSmoother{5},
		context.allocator,
	)
}

update :: proc(input: ^engine.GameInput, dt: f64) -> bool {

	if engine.input_pressed(input, .INPUT_MOUSE_BUTTON_LEFT) {
		engine.camera_send_trauma(camera, 0.5, 20, math.PI, 5)
	}

	engine.camera_update(camera, {f64(screen_width / 2), f64(screen_height / 2)}, dt)

	return true
}

render :: proc() -> ^engine.RenderCommandBuffer {
	// reset command buffer, it is being allocated in the hot loop
	// resetting here makes sure that memory doesnt build up
	engine.cmd_reset(state.cmdbuf)


	// set rect width
	rect_width := f64(screen_width) * 0.25

	// flush screen with a blank color
	engine.cmd_clear_screen(state.cmdbuf, engine.WHITE)

	engine.cmd_attach_camera(state.cmdbuf, camera)

	// draw red rectangle in the center of the screen
	engine.cmd_draw_rect(
		state.cmdbuf,
		engine.rect(
			f64(screen_width) / 2 - 0.5 * rect_width,
			f64(screen_height) / 2 - 0.5 * rect_width,
			rect_width,
			rect_width,
		),
		engine.RED,
	)

	engine.cmd_detach_camera(state.cmdbuf)

	engine.cmd_draw_debug_text(state.cmdbuf, {10, 10}, "Click to shake!!!", 4, engine.BLACK)


	return state.cmdbuf
}

shutdown :: proc() {

	// camera
	engine.camera_destroy(camera)

	// free state
	engine.game_state_destroy(state)
}
