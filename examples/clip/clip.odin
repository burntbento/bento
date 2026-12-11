package clip

import "bento:engine"
import "bento:execute"

state: ^engine.GameState

screen_width: int
screen_height: int

main :: proc() {
	platform_config := engine.PlatformConfig {
		title         = "clip",
		window_width  = 800,
		window_height = 600,
		fullscreen    = false,
		scale_mode    = .LINEAR,
		logging_level = .VERBOSE,
	}

	game_data := execute.Game {
		platform_config = platform_config,
		game_init       = init,
		game_update     = update,
		game_render     = render,
		game_shutdown   = shutdown,
	}

	execute.engine_run(&game_data)
}

init :: proc(platform: ^engine.Platform) {
	err: engine.Error
	state, err = engine.game_state_new(platform)
	if err != nil {
		panic(engine.fmt_error(err, context.temp_allocator))
	}

	screen_width, screen_height = state.platform.get_window_size()
}

update :: proc(input: ^engine.GameInput, dt: f64) -> bool {
	return true
}

render :: proc() -> ^engine.RenderCommandBuffer {
	engine.cmd_reset(state.cmdbuf)

	w := f64(screen_width)
	h := f64(screen_height)

	engine.cmd_clear_screen(state.cmdbuf, engine.WHITE)

	radius: f64 = 150
	clip_width := radius * 2
	clip := engine.rect(w / 2 - clip_width / 2, h / 2 - clip_width / 2, clip_width, clip_width)

	engine.cmd_set_clipping_rect(state.cmdbuf, clip)
	engine.cmd_draw_circle(
		state.cmdbuf,
		engine.circle(clip.x - radius, clip.y - radius, radius),
		engine.BLUE,
	)
	engine.cmd_draw_circle(
		state.cmdbuf,
		engine.circle(clip.x + clip.width - radius, clip.y - radius, radius),
		engine.BLUE,
	)
	engine.cmd_draw_circle(
		state.cmdbuf,
		engine.circle(clip.x - radius, clip.y + clip.height - radius, radius),
		engine.BLUE,
	)
	engine.cmd_draw_circle(
		state.cmdbuf,
		engine.circle(clip.x + clip.width - radius, clip.y + clip.height - radius, radius),
		engine.BLUE,
	)
	engine.cmd_end_clipping_rect(state.cmdbuf)

	engine.cmd_draw_rect_line(state.cmdbuf, clip, engine.BLACK)

	return state.cmdbuf
}

shutdown :: proc() {
	engine.game_state_destroy(state)
}
