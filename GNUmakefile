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

.PHONY: all test pdf install uninstall clean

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

# The documentation as PDF, on letter paper (override PAPER=a4).
#
# README.rst goes through podoc by default, or through pandoc:
# "make pdf PANDOC=pandoc".  podoc makes PDF only through ms, with
# groff; the README's raw ms blocks set its examples in a smaller size
# and move the table of contents to the front.  pandoc makes the PDF
# with LaTeX (its own ms output doesn't work with groff 1.25, which no
# longer has the font "C"); the listings package breaks lines too long
# for the page.  Both ignore the README's ".. contents::", so --toc
# makes the table of contents.
#
# The man page goes through groff, whose PDF is better than mandoc's.
# GROFF_BIN is put first on PATH so podoc finds the same groff.
PAPER     ?= letter
PANDOC    ?= podoc
GROFF_BIN ?= /usr/local/sw/versions/groff/1.25.0/bin
GROFF     ?= $(GROFF_BIN)/groff
ifeq ($(notdir $(firstword $(PANDOC))),podoc)
README_PDF_FLAGS := -t ms --pdf-engine-opt=-dpaper=$(PAPER) \
    --pdf-engine-opt=-P-p$(PAPER)
else
README_PDF_FLAGS := --syntax-highlighting=idiomatic \
    -V papersize=$(PAPER) -V geometry:margin=1in \
    -V 'header-includes=\lstset{basicstyle=\ttfamily\small, \
    columns=fixed,basewidth=0.5em,keepspaces=true,upquote=true, \
    breaklines=true,breakindent=2em}'
endif
PDFS := _build/README.pdf _build/unison-archives.1.pdf

pdf: $(PDFS)

_build/README.pdf: README.rst | _build
	PATH=$(GROFF_BIN):$$PATH $(PANDOC) -f rst -s --toc $(README_PDF_FLAGS) \
	    -o $@ $<

_build/unison-archives.1.pdf: man/unison-archives.1 | _build
	$(GROFF) -mdoc -Tpdf -ww -dpaper=$(PAPER) -P-p$(PAPER) $< > $@

# Installs under ~/.local by default: "make install PREFIX=/usr/local",
# or set BINDIR and MANDIR separately.  DESTDIR is put before them all,
# for staging.
PREFIX ?= $(HOME)/.local
BINDIR ?= $(PREFIX)/bin
MANDIR ?= $(PREFIX)/share/man

install: $(PROGRAM)
	install -d $(DESTDIR)$(BINDIR) $(DESTDIR)$(MANDIR)/man1
	install -m 755 $(PROGRAM) $(DESTDIR)$(BINDIR)/unison-archives
	install -m 644 man/unison-archives.1 $(DESTDIR)$(MANDIR)/man1/

uninstall:
	rm -f $(DESTDIR)$(BINDIR)/unison-archives \
	    $(DESTDIR)$(MANDIR)/man1/unison-archives.1

clean:
	rm -rf _build $(PROGRAM)
