
example ?= rectangle

flags = -file -vet -strict-style -vet-tabs -debug -warnings-as-errors -collection:bento=src

ifdef MSVC
 flags += -linker:msvc
endif

run-example:
	odin run ./examples/$(example)/$(example).odin $(flags)

build-example:
	odin build ./examples/$(example)/$(example).odin $(flags)

run-all:
	odin run ./examples/all $(flags)

generate-version:
	odin run ./scripts/generate_version.odin $(flags)

clean-version:
	odin run ./scripts/generate_version.odin $(flags) -- -clean

test:
	odin test ./tests --all-packages $(flags)
