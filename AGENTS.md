# AGENTS.md

Guidance for agents (and people) working on `unison-utils`.

## What this project is

Utilities for managing Unison's state directory, `~/.unison`. The
first one, `unison-archives`, lists the archive files there (`ar*`,
`fp*`, `lk*`, `tm*`, `sc*`) along with the hosts and roots each one
is for. That way, when a machine is reinstalled from scratch under
its old host name, the user can find the stale archives for that
machine and delete them, and the next sync starts from scratch instead
of propagating deletions to the central machine.

The work is planned in `PLAN.md`. Read it before starting anything,
and keep it current as work is done (see "How PLAN.md works" below).

## The Unison source this is based on

The user runs Unison 2.53.7, built from source in
`/usr/local/sw/src/lang/OCaml/unison/unison-2.53.7`. Facts about
Unison's files come from that source, mainly:

- `src/update.ml`: `archiveHash`, `archiveName`, `archiveName251`,
  `thisRootsGlobalName`, `loadArchiveLocal`, `storeArchiveLocal`,
  `verboseArchiveName`, and the archive locking code.
- `src/fpcache.ml`: the fingerprint cache (`fp*`) and its header.
- `src/lock.ml`: how lock files (`lk*`) are made.
- `src/os.ml`: `myCanonicalHostName`, `UNISONLOCALHOSTNAME`.
- `src/ubase/prefs.ml`: how profiles are read (`readAFile`,
  `parseLines`), including `include` and `source`.
- `src/clroot.ml`: how a root in a profile is parsed (`parseUri`,
  `parseRoot`).

When a behaviour of Unison matters, cite the file and function in
`PLAN.md`, and check it against the source rather than memory. If
the user upgrades Unison, recheck the facts in `PLAN.md`'s D1
Background, especially `archiveFormat` in `update.ml`.

## Rules

- **Never modify, delete or create anything in `~/.unison`** (or in
  `$UNISON`). The programs here read it. Deleting archives is the
  user's decision; at most a program prints the commands to do it.
- Open archive files read-only, and read only the text header lines.
  Archives can be tens of megabytes, and the rest is marshalled
  binary data that these tools don't need.
- Don't commit real archive files or real listings of `~/.unison` to
  the repository as test data: they hold the user's host names and
  paths. Make test fixtures with the fixture script (Phase D1.1) and
  made-up hosts such as `central` and `leaf1`.
- Temporary files go in `/usr/local/sw/tmp/claude-unison-utils-<session>`,
  not `/tmp`, which is RAM-backed on this machine. Delete that
  directory before the work ends.
- Don't commit, push or `git init` unless the user asks.

## Building

- OCaml 5.4.0 is installed as the system compiler (`/usr/bin/ocaml`),
  with `ocamlfind` and the `str` and `unix` libraries. `dune` is not
  installed and the opam switches are older (5.0.0, 4.14.1), so the
  build uses a plain `GNUmakefile` that calls `ocamlfind ocamlopt`
  with the system compiler.
- Use only the standard library and `unix`. Don't add opam
  dependencies without asking the user.
- `make` builds `unison-archives`; `make test` runs the tests;
  `make pdf` makes `_build/README.pdf` and
  `_build/unison-archives.1.pdf`; `make install` installs the
  program and man page under `~/.local` (`PREFIX`, `BINDIR`, `MANDIR`
  and `DESTDIR` change that); `make clean` removes build output.
  Test `install` with `DESTDIR` or `PREFIX` in the scratch directory,
  never into the real `~/.local` unless the user asks.
- `make pdf` uses podoc (`PANDOC=pandoc` for pandoc and LaTeX) for
  the README and groff for the man page, both with groff 1.25.0 from
  `GROFF_BIN`. The README's `.. raw:: ms` blocks are for podoc: the
  first sets the page and moves the table of contents to the front,
  and `.EX-SIZE`/`.EX-END` around each literal block set it smaller.
  A new literal block needs them too. After changing either document,
  run `make pdf` and look at the PDFs: no line of an example should
  run off the page, and groff (run with `-ww`) should print no
  warnings.
- Build with warnings enabled, and treat new warnings as errors
  to be fixed.

## Layout

| Path                      | Holds                                              |
|---------------------------|----------------------------------------------------|
| `GNUmakefile`             | build and test targets                             |
| `src/archive_file.ml(i)`  | naming and reading Unison's state files            |
| `src/profile.ml(i)`       | reading profiles and computing their archives' hashes |
| `src/unison_archives.ml`  | the command line program                           |
| `tests/make-fixtures`     | builds a directory of made-up state files          |
| `tests/run-tests`         | the tests, run by `make test`                      |
| `tests/test_archive_file.ml` | test program that prints what `Archive_file` and `Profile` read |
| `tests/*.expected`        | expected output                                    |
| `_build/`                 | build output (made by `make`, removed by `make clean`) |
| `README.rst`              | user documentation                                 |
| `man/unison-archives.1`   | the man page, in mdoc                              |
| `PLAN.md`                 | planned and finished work                          |

When a new module is added, add it to `MODULES` in `GNUmakefile`, in
dependency order, with a dependency line naming the `.cmi` and the
`.cmx` of each module it uses (ocamlopt needs both).

`tests/fixtures.expected` is made by the shell, not by the program
(`test_archive_file describe` must print the same):
if a change to `make-fixtures` changes it, check every changed line
by hand before accepting it.

## Testing

- `make test` builds a fixture directory with the fixture script,
  runs `unison-archives` on it with each option combination worth
  checking, and compares the output with the expected output in
  `tests/`.
- Fixture archives need only the three header lines plus some binary
  bytes after them. Their names must be the real hash of their header
  (`md5` of `thisRoot;roots;format`), so the script computes them.
- `make-fixtures` sets every state file's modification time, in UTC,
  and `run-tests` runs the program with `TZ=UTC`, so the listing's
  times are the same on every run. A new fixture needs a time too.
- `run-tests` also sets `UNISONLOCALHOSTNAME=central` and
  `HOME=/home/u`, which the profile fixtures' hashes assume. A test
  that needs real paths, such as a symbolic link, makes them under
  its scratch directory and checks with `grep`, since the paths
  differ from run to run.
- Also run the program on the real `~/.unison` (read-only) and check
  that every `ar*` file's hash verifies, but don't save that output in
  the repository.
- A new check is proved by planting the case it catches, for example
  an `ar` file renamed so its hash no longer matches its header.

## Documentation

- `README.rst` is the user documentation. After changing it, run
  `rst2html --halt=warning README.rst > /dev/null`, which must report
  nothing.
- `unison-archives --help` and `README.rst` must agree. `make test`
  checks that the README has `--help`'s usage line and a ``` ``OPTION`` ```
  entry for each option, but read both for the rest.
- `man/unison-archives.1` is the man page, in mdoc, and must agree
  with `--help` and `README.rst`. `make test` runs `mandoc -T lint`
  on it, which must report nothing, and checks that its SYNOPSIS is
  `--help`'s usage line and that it has an `.It Fl` entry for each
  option. Read it with `man -l man/unison-archives.1`. Don't use
  `.Xr` for a page that may not be installed (lint reports it), such
  as `unison`.

## How PLAN.md works

`PLAN.md` has four `##` sections: Conventions for changes,
Developments, Enhancements and Bug Fixes.

- **Developments** (`D1`, `D2`, ...) are the work that builds the
  programs in the first place.
- **Enhancements** (`E1`, `E2`, ...) are new functionality added
  after a program is in use. The section starts empty; when the user
  asks for new functionality to an existing program, add it there.
- **Bug Fixes** (`B1`, `B2`, ...) are defects found in the programs.
  The section starts empty.

Numbering:

- An ID is never reused or renumbered, even after its work is done or
  dropped, so commit messages and notes can cite it.
- A phase is the effort's ID plus the phase number: Phase D1.2 is
  phase 2 of D1, Phase E1.2 is phase 2 of E1. A bug fix big enough to
  need phases uses the same scheme: Phase B3.1.
- An item within a phase adds a letter: D1.2a.
- Heading levels are fixed:

  | Level   | Holds                                                         |
  |---------|---------------------------------------------------------------|
  | `##`    | the sections                                                  |
  | `###`   | one effort: `Development D1: ...`, `Enhancement E1: ...` or `Bug B1: ...` |
  | `####`  | a phase, `Phase D1.2: ...`, or another part of an effort      |
  | `#####` | an item within a phase: `D1.2a. ...`                          |

- Each effort has, as `####` parts before its phases, a Background
  (what was found and where, with dates), an Order (which phase is
  next and what depends on what), and at the end, if there are any,
  Open questions.

Keeping it current:

- When a phase is finished, start its text with `Done, YYYY-MM-DD.`
  and record how the work differs from the plan, rather than deleting
  the plan. Update the effort's Order.
- A phase that is dropped stays, with `Dropped, YYYY-MM-DD.` and the
  reason.
- When the user decides an open question, move the decision into the
  effort's text with the date, and remove the question.
- Use absolute dates, never "today" or "yesterday".
