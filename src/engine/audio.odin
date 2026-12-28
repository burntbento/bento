package engine

import "core:mem"
import "core:strings"

@(private)
AUDIO_MAX_SOUNDS :: 128

@(private)
AudioAsset :: struct {
	format, channels, freq: int,
	buffer:                 [^]u8,
	length:                 u32,
	path:                   string,
	data:                   bool,
}

AudioClip :: struct {
	asset: ^AudioAsset,
	ok:    bool,
}

AudioSettings :: struct {
	loop:      bool,
	volume:    f64,
	allocator: mem.Allocator,
}

Sound :: struct {
	clip:            AudioClip,
	settings:        AudioSettings,
	platform_handle: int,
}

AudioSystem :: struct {
	sounds:      [AUDIO_MAX_SOUNDS]Sound,
	assets:      map[string]AudioAsset,
	sound_count: int,
	allocator:   mem.Allocator,
}

audio_system: ^AudioSystem

audio_settings_new :: proc(
	volume: f64,
	loop := true,
	allocator := context.allocator,
) -> ^AudioSettings {
	settings := new(AudioSettings, allocator)
	settings.loop = loop
	settings.volume = volume
	settings.allocator = allocator
	return settings
}

audio_settings_destroy :: proc(audio_settings: ^AudioSettings) {
	allocator := audio_settings.allocator
	free(audio_settings, allocator)
}

audio_init :: proc(allocator := context.allocator) {
	audio_system = new(AudioSystem, allocator)
	audio_system.assets = make(map[string]AudioAsset, allocator)
	audio_system.allocator = allocator
	reserve(&audio_system.assets, AUDIO_MAX_SOUNDS)
}

@(private)
audio_play_internal :: proc(clip: AudioClip, settings: ^AudioSettings) -> int {
	if (!clip.ok) {
		return -1
	}
	asset := clip.asset
	handle := engine_game_state.platform.play_sound(
		asset.format,
		asset.channels,
		asset.freq,
		asset.buffer,
		int(asset.length),
		settings.volume,
	)
	return handle
}

audio_repeat :: proc(clip: AudioClip, settings: ^AudioSettings) {
	audio_play_internal(clip, settings)
}


audio_update :: proc() {
	sounds_to_delete: [AUDIO_MAX_SOUNDS]int = {}
	deletion_count := 0

	defer {
		for i := deletion_count - 1; i >= 0; i -= 1 {
			audio_system.sounds[sounds_to_delete[i]] =
				audio_system.sounds[audio_system.sound_count - 1]
			audio_system.sound_count -= 1
		}
	}

	for i in 0 ..< audio_system.sound_count {
		sound: ^Sound = &audio_system.sounds[i]
		if (!engine_game_state.platform.is_sound_playing(sound.platform_handle)) {
			if (sound.settings.loop) {
				audio_repeat(sound.clip, &sound.settings)
			} else {
				sounds_to_delete[deletion_count] = i
				deletion_count += 1
			}
		}
	}
}

audio_shutdown :: proc() {
	allocator := audio_system.allocator
	for _, asset in audio_system.assets {
		if asset.data {
			engine_game_state.platform.free_mem(asset.buffer)
		}
	}
	delete(audio_system.assets)
	free(audio_system, allocator)
	engine_game_state.platform.destroy_all_sounds()
}

// loads clip with asset cache
// safe to recall to get the clip without allocating memory
audio_load :: proc(path: string) -> AudioClip {
	if clip, ok := engine_game_state.asset_cache.audio_cache[path]; ok {
		return clip
	}
	clip := audio_load_private(path)
	key := strings.clone(path, engine_game_state.global_allocator)
	engine_game_state.asset_cache.audio_cache[key] = clip
	return clip
}

@(private)
audio_load_private :: proc(path: string) -> AudioClip {
	clip: AudioClip

	c_path := strings.clone_to_cstring(path)
	defer delete(c_path)

	size := engine_game_state.platform.get_file_size(c_path)
	buffer := make([]u8, size, engine_game_state.scratch_allocator)

	engine_game_state.platform.load_file(c_path, raw_data(buffer), size)
	assert(size > 0)

	format, channels, freq: int
	audio_buffer: [^]u8
	audio_length: u32
	if (!engine_game_state.platform.load_sound(
			   raw_data(buffer),
			   size,
			   &format,
			   &channels,
			   &freq,
			   &audio_buffer,
			   &audio_length,
		   )) {
		return clip
	}

	asset := AudioAsset {
		format   = format,
		channels = channels,
		freq     = freq,
		buffer   = audio_buffer,
		length   = audio_length,
		path     = path,
		data     = true,
	}

	_, ptr, _ := map_upsert(&audio_system.assets, path, asset)
	if ptr == nil {
		return clip
	}

	clip.asset = ptr
	clip.ok = true
	return clip
}

audio_pause :: proc(handle: int) -> bool {
	return engine_game_state.platform.pause_sound(handle)
}

audio_resume :: proc(handle: int) -> bool {
	return engine_game_state.platform.resume_sound(handle)
}

audio_set_volume :: proc(handle: int, volume: f64) -> bool {
	return engine_game_state.platform.set_sound_volume(handle, volume)
}

audio_play :: proc(clip: AudioClip, settings: ^AudioSettings) -> int {
	if audio_system.sound_count >= AUDIO_MAX_SOUNDS {
		return -1
	}

	handle := audio_play_internal(clip, settings)

	sound := Sound {
		clip            = clip,
		settings        = settings^,
		platform_handle = handle,
	}

	audio_system.sounds[audio_system.sound_count] = sound
	audio_system.sound_count += 1
	return handle
}
