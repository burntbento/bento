package engine

import "core:mem"

/*
	 Signals package for a pub sub system.

	 based on https://hump.readthedocs.io/en/latest/signal.html
*/
Signals :: struct {
	registry:  map[string][dynamic]proc(ctx: rawptr),
	// procs
	register:  proc(self: ^Signals, event: string, callback: proc(ctx: rawptr)) -> bool,
	emit:      proc(self: ^Signals, event: string, ctx: rawptr) -> bool,
	clear:     proc(self: ^Signals, event: string) -> bool,
	delete:    proc(self: ^Signals, event: string) -> bool,
	reset:     proc(self: ^Signals),
	destroy:   proc(self: ^Signals),
	allocator: mem.Allocator,
}

signals_new :: proc(allocator := context.allocator) -> ^Signals {
	signals := new(Signals, allocator)
	signals.allocator = allocator
	signals.registry = make(map[string][dynamic]proc(ctx: rawptr), allocator)

	// procs
	signals.register = signals_register
	signals.emit = signals_emit
	signals.destroy = signals_destroy
	signals.clear = signals_clear_event
	signals.reset = signals_reset
	signals.delete = signals_delete_event
	return signals
}

signals_register :: proc(signals: ^Signals, event: string, callback: proc(ctx: rawptr)) -> bool {
	if _, ok := signals.registry[event]; !ok {
		signals.registry[event] = make([dynamic]proc(ctx: rawptr), signals.allocator)
	}
	append(&signals.registry[event], callback)
	return true
}

signals_emit :: proc(signals: ^Signals, event: string, ctx: rawptr) -> bool {
	callbacks, ok := signals.registry[event]
	if !ok {
		return false
	}
	// run callbacks
	for callback in callbacks {
		if callback == nil do continue
		callback(ctx)
	}

	return true
}

/*
	 Clear will clear the event array but keep the underlying memory allocation
*/
signals_clear_event :: proc(signals: ^Signals, event: string) -> bool {
	if _, ok := signals.registry[event]; !ok {
		return false
	}
	clear(&signals.registry[event])
	return true
}

/*
	 Deletes the array and key for event
*/
signals_delete_event :: proc(signals: ^Signals, event: string) -> bool {
	if _, ok := signals.registry[event]; !ok {
		return false
	}
	// delete array
	delete(signals.registry[event])
	// delete key
	delete_key(&signals.registry, event)
	return true
}

/*
	 Reset the signals registry, deletes arrays and keys. Zeros the underlying map.
*/
signals_reset :: proc(signals: ^Signals) {
	for key, callbacks in signals.registry {
		delete(callbacks)
		delete_key(&signals.registry, key)
	}
	clear_map(&signals.registry)
}


signals_destroy :: proc(signals: ^Signals) {
	allocator := signals.allocator
	for _, callbacks in signals.registry {
		delete(callbacks)
	}
	delete(signals.registry)
	free(signals, allocator)
}
