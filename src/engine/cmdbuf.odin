package engine

// render comand buffer structure
MAXCOMMANDS :: 4096

get_cmd_buffer :: proc() -> ^RenderCommandBuffer {
	return engine_game_state.cmdbuf
}

// render command types

RenderCommandSetBlendMode :: struct {
	mode: BlendMode,
}

RenderCommandAttachShader :: struct {
	shader: int,
}

RenderCommandDetachShader :: struct {}

RenderCommandShaderSend :: struct {
	shader: int,
	name:   string,
	value:  ShaderValue,
}

RenderCommandPresentCanvas :: struct {
	position:             Vector2,
	scale, rotation:      f64,
	pivot:                Vector2,
	canvas_handle:        int,
	color:                Color,
	flip_x, flip_y:       bool,
	stretch_x, stretch_y: int,
}

RenderCommandAttachCanvas :: struct {
	canvas: int,
}

RenderCommandDetachCanvas :: struct {}

RenderCommandClearScreen :: struct {
	color: Color,
}

RenderCommandDrawLine :: struct {
	x1, y1, x2, y2: f64,
	color:          Color,
}

RenderCommandDrawCircle :: struct {
	circle: Circle,
	color:  Color,
}

RenderCommandDrawArc :: struct {
	center:      Vector2,
	radius:      f32,
	start_angle: f32,
	end_angle:   f32,
	thickness:   f32,
	color:       Color,
}

RenderCommandDrawRect :: struct {
	rect:  Rect,
	color: Color,
}

RenderCommandSetClippingRect :: struct {
	rect: Rect,
}
RenderCommandEndClippingRect :: struct {}

RenderCommandDrawRectLine :: struct {
	using _: RenderCommandDrawRect,
}

RenderCommandDrawDebugText :: struct {
	position: Vector2,
	text:     string,
	scale:    f32,
	color:    Color,
}

RenderCommandDrawText :: struct {
	position: Vector2,
	text:     string,
	font:     int,
	color:    Color,
}

RenderCommandDrawSprite :: struct {
	position:             Vector2,
	scale, rotation:      f64,
	pivot:                Vector2,
	texture:              int,
	texture_rect:         Rect,
	color:                Color,
	flip_x, flip_y:       bool,
	stretch_x, stretch_y: int,
}

RenderCommandAttachCamera :: struct {
	cam: ^Camera2D,
}

RenderCommandDetachCamera :: struct {}


// add to render command tagged union
RenderCommand :: union {
	RenderCommandClearScreen,
	RenderCommandDrawRect,
	RenderCommandDrawSprite,
	RenderCommandDrawDebugText,
	RenderCommandAttachCamera,
	RenderCommandDetachCamera,
	RenderCommandDrawRectLine,
	RenderCommandDrawText,
	RenderCommandDrawCircle,
	RenderCommandSetClippingRect,
	RenderCommandEndClippingRect,
	RenderCommandDrawArc,
	RenderCommandDrawLine,
	RenderCommandAttachCanvas,
	RenderCommandDetachCanvas,
	RenderCommandPresentCanvas,
	RenderCommandAttachShader,
	RenderCommandDetachShader,
	RenderCommandShaderSend,
	RenderCommandSetBlendMode,
}

// buffer to be read and written to
RenderCommandBuffer :: struct {
	commands: [MAXCOMMANDS]RenderCommand,
	count:    int,
}


// pushes commands to the cmd buffer
@(private)
cmd_push :: proc(cmd: RenderCommand) {
	cmdbuf := engine_game_state.cmdbuf
	if cmdbuf.count >= MAXCOMMANDS {
		engine_game_state.platform.logger(.ERROR, "Reached max render commands: %d", MAXCOMMANDS)
		return
	}
	cmdbuf.commands[cmdbuf.count] = cmd
	cmdbuf.count += 1
}

cmd_reset :: proc() {
	engine_game_state.cmdbuf.count = 0
}


// Must be destroyed with rendercommand_destroy
rendercommandbuffer_new :: proc(allocator := context.allocator) -> ^RenderCommandBuffer {
	cmdbuf := new(RenderCommandBuffer, allocator)
	return cmdbuf
}

rendercommandbuffer_destroy :: proc(cmdbuf: ^RenderCommandBuffer, allocator := context.allocator) {
	free(cmdbuf, allocator)
}


// command interfaces

// sends a single color to clear screen
clear_screen :: proc(color: Color) {
	cmd_push(RenderCommandClearScreen{color = color})
}

// draw circle filled
draw_circle :: proc(circle: Circle, color: Color) {
	cmd_push(RenderCommandDrawCircle{circle = circle, color = color})
}

// draw arc
draw_arc :: proc(
	center: Vector2,
	radius, start_angle, end_angle, thickness: f32,
	color: Color,
) {
	cmd_push(
		RenderCommandDrawArc{center, radius, start_angle, end_angle, thickness, color},
	)
}

// draws a single rectangle
draw_rect :: proc(rect: Rect, color: Color) {
	cmd_push(RenderCommandDrawRect{rect = rect, color = color})
}

// draws a single rectangle outline
draw_rect_line :: proc(rect: Rect, color: Color) {
	cmd_push(RenderCommandDrawRectLine{rect = rect, color = color})
}

// draws a single sprite
// stretch x and y will stretch the texture the additional pixels
draw_sprite :: proc(
	position: Vector2,
	scale, rotation: f64,
	pivot: Vector2,
	texture: int,
	texture_rect: Rect,
	color: Color,
	flip_x, flip_y: bool,
	stretch_x: int = 0,
	stretch_y: int = 0,
) {
	cmd_push(RenderCommandDrawSprite {
		position = position,
		scale = scale,
		rotation = rotation,
		pivot = pivot,
		texture = texture,
		texture_rect = texture_rect,
		color = color,
		flip_x = flip_x,
		flip_y = flip_y,
		stretch_x = stretch_x,
		stretch_y = stretch_y,
	})
}


// draw debug text
draw_debug_text :: proc(
	position: Vector2,
	text: string,
	scale: f32,
	color: Color,
) {

	cmd_push(
		RenderCommandDrawDebugText{position = position, text = text, scale = scale, color = color},
	)
}

// draw text with font
draw_text :: proc(
	position: Vector2,
	text: string,
	font: int,
	color: Color,
) {
	cmd_push(
		RenderCommandDrawText{position = position, text = text, font = font, color = color},
	)
}

// attach & detach camera
attach_camera :: proc(cam: ^Camera2D) {
	cmd_push(RenderCommandAttachCamera{cam = cam})
}

detach_camera :: proc() {
	cmd_push(RenderCommandDetachCamera{})
}

// set and end clipping rect
set_clipping_rect :: proc(rect: Rect) {
	cmd_push(RenderCommandSetClippingRect{rect = rect})
}

end_clipping_rect :: proc() {
	cmd_push(RenderCommandEndClippingRect{})
}

// draw line
draw_line :: proc(x1, y1, x2, y2: f64, color: Color) {
	cmd_push(RenderCommandDrawLine{x1, y1, x2, y2, color})
}

// canvas
attach_canvas :: proc(canvas: int) {
	cmd_push(RenderCommandAttachCanvas{canvas = canvas})
}

detach_canvas :: proc() {
	cmd_push(RenderCommandDetachCanvas{})
}

present_canvas :: proc(
	position: Vector2,
	scale, rotation: f64,
	pivot: Vector2,
	canvas_handle: int,
	color: Color,
	flip_x, flip_y: bool,
	stretch_x, stretch_y: int,
) {
	cmd_push(RenderCommandPresentCanvas {
		position,
		scale,
		rotation,
		pivot,
		canvas_handle,
		color,
		flip_x,
		flip_y,
		stretch_x,
		stretch_y,
	})
}

// shaders
attach_shader :: proc(shader_handle: int) {
	cmd_push(RenderCommandAttachShader{shader = shader_handle})
}

detach_shader :: proc() {
	cmd_push(RenderCommandDetachShader{})
}

shader_send :: proc(
	shader_handle: int,
	name: string,
	value: ShaderValue,
) {
	cmd_push(RenderCommandShaderSend{shader_handle, name, value})
}

set_blend_mode :: proc(mode: BlendMode) {
	cmd_push(RenderCommandSetBlendMode{mode})
}
