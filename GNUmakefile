# Build unison-archives with the system OCaml compiler through ocamlfind.
# dune isn't installed, and the opam switches are older than the system
# compiler, so the default is the system ocamlfind.  Override with
# "make OCAMLFIND=ocamlfind" to use whatever is on PATH.

OCAMLFIND ?= /usr/bin/ocamlfind
PACKAGES  := unix
# All warnings, less the ones that only complain about style, as errors.
WARNINGS  := +a-4-40-41-42-44-45-70
OCAMLOPT  := $(OCAMLFIND) ocamlopt -package $(PACKAGES) -w $(WARNINGS) \
             -warn-error +a -I _build

PROGRAM   := unison-archives
# In dependency order.
MODULES   := archive_file profile unison_archives

CMX := $(MODULES:%=_build/%.cmx)

# The test program, which uses Archive_file directly.
TEST_PROGRAM := _build/test_archive_file

.PHONY: all test clean

all: $(PROGRAM)

$(PROGRAM): $(CMX)
	$(OCAMLOPT) -linkpkg -o $@ $^

_build:
	mkdir -p _build

_build/%.cmi: src/%.mli | _build
	$(OCAMLOPT) -c -o $@ $<

_build/%.cmx: src/%.ml | _build
	$(OCAMLOPT) -c -o $@ $<

_build/%.cmx: tests/%.ml | _build
	$(OCAMLOPT) -c -o $@ $<

$(TEST_PROGRAM): _build/archive_file.cmx _build/profile.cmx \
                 _build/test_archive_file.cmx
	$(OCAMLOPT) -linkpkg -o $@ $^

# A module with an interface needs its .cmi before its .cmx.  A module
# that uses another needs that module's .cmx too, not just its .cmi:
# ocamlopt inlines across modules, so a .cmx records the .cmx of each
# module it uses, and linking fails if it is older.
_build/archive_file.cmx: _build/archive_file.cmi
_build/profile.cmx: _build/profile.cmi _build/archive_file.cmi \
                    _build/archive_file.cmx
_build/unison_archives.cmx: _build/archive_file.cmi _build/archive_file.cmx \
                            _build/profile.cmi _build/profile.cmx
_build/test_archive_file.cmx: _build/archive_file.cmi _build/archive_file.cmx \
                              _build/profile.cmi _build/profile.cmx

test: $(PROGRAM) $(TEST_PROGRAM)
	tests/run-tests ./$(PROGRAM) $(TEST_PROGRAM)

clean:
	rm -rf _build $(PROGRAM)
