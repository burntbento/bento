package engine

import "core:math"
import "core:math/noise"
import "core:mem"

LerpSmoother :: struct {
	speed: f64,
}

// linearSmoother lerps uniformly from src to dst
LinearSmoother :: struct {
	speed: f64,
}

Smoother :: union {
	LerpSmoother,
	LinearSmoother,
}

Camera2D :: struct {
	target:           Vector2,
	offset:           Vector2,
	rotation:         f64,
	zoom:             f64,
	smoother:         Smoother,

	// camera shake: based off this talk
	// Math for Game Programmers: Juicing your Cameras with Math
	// https://www.youtube.com/watch?v=tu-Qe66AvtY&list=PLDK-iQdziac0
	trauma:           f64,
	trauma_offset:    [2]f64,
	trauma_angle:     f64,
	trauma_time:      f64,
	trauma_frequency: f64,
	max_offset:       f64,
	max_angle:        f64,
	allocator:        mem.Allocator,
}

camera_init :: proc(
	x: f64 = 0.0,
	y: f64 = 0.0,
	offset_x: f64 = 0.0,
	offset_y: f64 = 0.0,
	rotation: f64 = 0.0,
	zoom: f64 = 1.0,
	smoother: Smoother = nil,
	allocator := context.allocator,
) -> ^Camera2D {
	cam := new(Camera2D, allocator)
	cam.target.x = x
	cam.target.y = y
	cam.offset = vector2(offset_x, offset_y)
	cam.rotation = rotation
	cam.zoom = zoom
	cam.smoother = smoother
	cam.allocator = allocator
	return cam
}

@(private)
update_smoother_lerp :: proc(cam: ^Camera2D, dx, dy, speed, dt: f64) {
	assert(speed >= 0.0)
	t := 1.0 - math.exp(-speed * dt)
	cam.target.x += (dx) * t
	cam.target.y += (dy) * t
}

@(private)
update_smoother_linear :: proc(cam: ^Camera2D, dx, dy, speed, dt: f64) {
	assert(speed >= 0.0)
	udx, udy := dx, dy
	// normalise direction
	d := math.sqrt(dx * dx + dy * dy)
	dts := math.min(speed * dt, d)
	if d > 0 {
		udx, udy = dx / d, dy / d
	}
	cam.target.x += udx * dts
	cam.target.y += udy * dts
}

camera_send_trauma :: proc(
	cam: ^Camera2D,
	trauma: f64,
	max_offset: f64,
	max_angle: f64,
	frequency: f64,
) {
	cam.trauma = math.min(cam.trauma + trauma, 1)
	cam.trauma_frequency = frequency
	cam.max_offset = max_offset
	cam.max_angle = max_angle
}

camera_update_smoother :: proc(cam: ^Camera2D, target: Vector2, dt: f64) {
	dx, dy := target.x - cam.target.x, target.y - cam.target.y
	switch v in cam.smoother {
	case LerpSmoother:
		update_smoother_lerp(cam, dx, dy, v.speed, dt)
	case LinearSmoother:
		update_smoother_linear(cam, dx, dy, v.speed, dt)
	case:
		cam.target.x = target.x
		cam.target.y = target.y
	}
}

@(private)
_camera_apply_shake :: proc(cam: ^Camera2D, dt: f64) {
	if cam.trauma > 0 {
		defer cam.trauma = math.max(cam.trauma - dt, 0)

		cam.trauma_time += dt
		shake := cam.trauma * cam.trauma
		coord := noise.Vec2{cam.trauma_time * cam.trauma_frequency, 0}


		offset_x := cam.max_offset * shake * f64(noise.noise_2d(0, coord))
		offset_y := cam.max_offset * shake * f64(noise.noise_2d(1, coord))
		angle := cam.max_angle * shake * f64(noise.noise_2d(3, coord))

		cam.trauma_offset = {offset_x, offset_y}
		cam.trauma_angle = angle
	} else {
		camera_kill_trauma(cam)
	}
}

camera_kill_trauma :: proc(cam: ^Camera2D) {
	cam.trauma_offset = {0, 0}
	cam.trauma_angle = 0
}

camera_update :: proc(cam: ^Camera2D, target: Vector2, dt: f64) {
	camera_update_smoother(cam, target, dt)
	_camera_apply_shake(cam, dt)
}

camera_destroy :: proc(cam: ^Camera2D) {
	allocator := cam.allocator
	free(cam, allocator)
}

camera_world_to_screen :: proc(cam: ^Camera2D, position: Vector2) -> Vector2 {

	rx := position.x - cam.target.x - cam.trauma_offset.x
	ry := position.y - cam.target.y - cam.trauma_offset.y

	s, c := math.sincos(cam.rotation + cam.trauma_angle)

	x := rx * c - ry * s
	y := rx * s + ry * c

	return vector2(x * cam.zoom + cam.offset.x, y * cam.zoom + cam.offset.y)
}

camera_screen_to_world :: proc(cam: ^Camera2D, position: Vector2) -> Vector2 {
	rx := (position.x - cam.offset.x) / cam.zoom
	ry := (position.y - cam.offset.y) / cam.zoom

	s, c := math.sincos(cam.rotation + cam.trauma_angle)

	x := rx * c + ry * s
	y := -rx * s + ry * c

	return vector2(x + cam.target.x + cam.trauma_offset.x, y + cam.target.y + cam.trauma_offset.y)
}

camera_attach :: proc(cmdbuf: ^RenderCommandBuffer, cam: ^Camera2D) {
	cmd_attach_camera(cmdbuf, cam)
}

camera_detach :: proc(cmdbuf: ^RenderCommandBuffer) {
	cmd_detach_camera(cmdbuf)
}
