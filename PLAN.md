# PLAN.md

Planned work on `unison-utils`, utilities for Unison's state
directory, `~/.unison`, in three sections:

- **Developments**: building the programs in the first place. Each
  effort is its own subsection, numbered D1, D2, D3, ...
- **Enhancements**: new functionality for a program already in use,
  numbered E1, E2, E3, ...
- **Bug Fixes**: defects found in the programs, numbered B1, B2, B3, ...

How the numbering works:

- An ID is never reused or renumbered, even after its work is done or
  dropped, so commit messages and notes can cite it.
- A phase is written as the effort's ID plus the phase number:
  Phase D1.2 is phase 2 of D1, and Phase E1.2 is phase 2 of E1. A bug
  fix big enough to need phases uses the same scheme: Phase B3.1.
- An item within a phase adds a letter: D1.2a.
- Heading levels are fixed:

  | Level   | Holds                                                                       |
  |---------|-----------------------------------------------------------------------------|
  | `##`    | the sections: Conventions, Developments, Enhancements and Bug Fixes         |
  | `###`   | one effort: `Development D1: ...`, `Enhancement E1: ...` or `Bug B1: ...`  |
  | `####`  | a phase, `Phase D1.2: ...`, or another part of an effort                    |
  | `#####` | an item within a phase: `D1.2a. ...`                                        |

- A finished phase starts with `Done, YYYY-MM-DD.` and says how the
  work differs from the plan. A dropped phase starts with
  `Dropped, YYYY-MM-DD.` and says why. Neither is deleted.

## Conventions for changes

- The programs only read `~/.unison`. They never delete, rename or
  write anything there. Where deleting is the point, a program prints
  the commands and the user runs them.
- Read only the text header of an archive file. Don't decode the
  marshalled data after it.
- Everything about Unison's file names and headers goes in
  `src/archive_file.ml`, so that the programs stay thin drivers.
- Messages to the user go to standard error and start with the
  program's name. A file that can't be read or understood is reported
  and listed as unknown; it doesn't stop the run.
- Each fact about Unison's behaviour cites the file and function in
  the Unison 2.53.7 source
  (`/usr/local/sw/src/lang/OCaml/unison/unison-2.53.7/src`).

For each change:

1. `make` builds with no warnings.
2. `make test` passes. Any change to the expected output must be one
   the change means to make.
3. Run the program on the real `~/.unison` and check that every `ar`
   file's hash still verifies and that no file is missing from the
   listing. Don't keep this output in the repository.
4. Prove a new check works by planting the case it catches in a
   fixture, for example an `ar` file whose name doesn't match its
   header.
5. Document the change in `README.rst` and `--help`, and run
   `rst2html --halt=warning README.rst > /dev/null`, which must report
   nothing.

## Developments

### Development D1: `unison-archives`, listing archive files by host

Lists each set of archive files in `~/.unison` with the host and root
it belongs to and the roots it synchronizes, so that the user can see
which files to delete when a machine has been reinstalled from
scratch under its old host name.

#### D1 Background

The problem, as the user described it on 2026-12-11: the user syncs
many machines with Unison, mostly in a star with one central
machine. When one of them is reinstalled from scratch and keeps its
host name, its old `ar*` and `fp*` files can still be in `~/.unison`.
Unison then sees every file on that machine as deleted, and by
default propagates the deletions to the central machine. There are
too many to reverse by hand, so the user wants to find the archive
files for that machine and delete them first.

On 2026-12-11 the Unison 2.53.7 source was checked for how these files
are named and written:

- `update.ml`, `archiveName`: each set of state files shares one
  32-digit hexadecimal hash *h* and differs in a two-letter prefix:
  `ar`*h* is the archive, `tm`*h* the new archive while it is being
  committed, `sc`*h* the scratch archive, `lk`*h* the lock and
  `fp`*h* the fingerprint cache.
- `update.ml`, `archiveHash`: *h* is the MD5, in hexadecimal, of
  *thisRoot*`;`*roots*`;`*format*, where *thisRoot* is this machine's
  root, *roots* is every root of the sync in canonical order joined
  with `, `, and *format* is `archiveFormat`, which is 23 in 2.53.7.
  `archiveName251` computes the names of archives written by versions
  up to 2.51.5 the same way, with format 22. (On Windows those kept
  only 6 digits; this project needn't handle that.)
- A root is written `//`*host*`/`*path* (`common.ml`, `root2string`),
  so `//central//home/u` is `/home/u` on `central`. The host is the
  machine's own name as Unison sees it (`os.ml`,
  `myCanonicalHostName`): the `UNISONLOCALHOSTNAME` environment
  variable, or `gethostname()`, or the `clientHostName` preference.
  A `rootalias` preference can replace a root's name with any string
  (`update.ml`, `root2stringOrAlias`).
- `update.ml`, `storeArchiveLocal`: an archive (`ar`, and also `tm`
  and `sc`, which are written the same way) starts with three text
  lines, then marshalled binary data:

  ```
  Unison archive format 23
  Archive for root //central//home/u synchronizing roots //central//home/u, //leaf1//home/u
  Written at 2026-12-10 at 20:00:03 - case sensitive mode\030Sync: ACL\030Sync: xattr
  ```

  `\030` is the byte 0x1E. What follows the first one names features
  the archive needs. Format 22 archives have the same first two lines.
- `fpcache.ml`, `init`: the fingerprint cache starts with the line
  `Unison fingerprint cache format 3` (format 2 in older versions),
  then binary records of paths and fingerprints. It holds no host
  or root names, so its host is known only from the `ar` file with the
  same hash.
- `lock.ml`, `acquire`: a lock is an empty file. Unison makes it as
  `lk`*h* plus its process ID, links it to `lk`*h*, and removes the
  temporary name, so a crash can leave either name behind.
- `ubase/util.ml`, `unisonDir`: the directory is `$UNISON` if that is
  set, and `~/.unison` otherwise.

So in the star, each pair of machines has two archives: one on the
central machine, whose *thisRoot* is the central root, and one on the
other machine, whose *thisRoot* is that machine's root. Both list the
same *roots*, and their hashes differ.

What Unison does when they are deleted (`update.ml`, `doArchiveCrashRecovery`
and `loadArchiveOnRoot`):

- If the archive is missing on some hosts but not others, Unison
  stops with "The archive file is missing on some hosts", naming each
  archive as "should be DELETED" or "is MISSING". So deleting only the
  reinstalled machine's archive is safe: the next run names the
  central machine's archive to delete.
- If it is missing on every host, Unison starts from scratch: a file
  on only one side is copied to the other, and a file that differs is
  a conflict. Nothing is deleted.
- `unison -ignorearchives` gets the same result for one run without
  deleting anything. It is a good choice for a single profile; this
  program is for finding all of them, and for clearing out the old
  files.

`~/.unison` on `central`, examined on 2026-12-11, read-only, has 47 `ar`
files (25 in format 22 and 22 in format 23), 51 `fp` files and no
`lk`, `tm` or `sc` files. Each `ar` file's name matched the MD5 of its
header computed as above. Four `fp` files have no `ar` file with
their hash, so their host can't be read from `~/.unison`.

#### D1 Design

```
unison-archives [-d DIR] [-H HOST]... [--rm | --verify-only]
```

- `-d DIR`: the directory to read. Default `$UNISON`, else
  `~/.unison`.
- `-H HOST`: only list the sets where *HOST* is *thisRoot*'s host or
  one of the other roots' hosts. May be given more than once.
  Matching ignores case. A host is matched in full or up to its first
  `.`, so `-H leaf3` matches `leaf3.example.org` too, and the
  listing shows which (`-H matches ...`). Files with no readable
  archive have no host, so `-H` leaves them out and says how many it
  left out. A `-H` that matches no host is reported on standard
  error and makes the exit status 1. `-H ""` is refused.
- `--rm`: print, instead of the listing, `rm --` commands for every
  file in the selected sets, one per line, each file name quoted for
  the shell and given as an absolute path, with a comment line
  before each set saying which roots it is for, and any problem with
  its files. The commands start with a comment saying to run them only
  while Unison isn't running. A set with a hash mismatch is included:
  Unison never reads it, so it is only clutter. Without `-H`, `--rm`
  is refused, so that it can't print commands to delete everything.
- `--verify-only`: print only problems, one `FILE: why` line each:
  hash mismatches, unreadable files, sets whose header came from a
  `tm` or `sc` file because there is no readable `ar` file, and files
  with no readable archive at all. Exit status 1 if there are any.
  It can't be given with `--rm`.
- Exit status: 0 if all went well, 1 if `--verify-only` found problems
  or a `-H` matched no host, 2 for a usage error or a directory that
  can't be read.

The listing, sorted by *thisRoot*'s host, then *thisRoot*, then
*roots*:

```
central  //central//home/u
  syncs with  //leaf1//home/u
  format 23, written 2026-12-10 at 20:00:03, case sensitive mode
  arac5ebccf1269c8a601320991dc8e946b  13407048  2026-12-10 20:00
  fpac5ebccf1269c8a601320991dc8e946b    912345  2026-12-10 20:00

Unknown (no readable archive with this hash)
  fp2bc37d697697a8d9f60ec51aa1b2ad7b    430122  2024-01-04 20:55
```

- "syncs with" lists the roots other than *thisRoot*. In the star it
  is one root; a root on the same host as *thisRoot* (a local disk
  pair like `//central//run/media/u/Backup`) is listed the same way.
- A set whose `ar` file is missing but whose `tm` or `sc` file exists
  takes its header from that file, marked as such.
- A hash mismatch is shown on the set, not hidden.
- Sets are sorted by host ignoring case. A root with no host (D1.2c)
  is shown under "(no host)", after the hosts.
- A file that couldn't be read is followed by a `problem:` line saying
  why. A set with no readable header goes under "Unknown".
- Times are local time.
- Files in the directory that aren't state files (`*.prf`, `unison.log`,
  directories) are ignored silently.

#### D1 Order

Do the phases in order: D1.1, D1.2, D1.3, D1.4, then D1.5. Each
builds on the one before.

All of D1's phases are done (2026-12-11), and its open questions are
decided (D1 Decisions).

#### Phase D1.1: The project and the build

Done, 2026-12-11. `make`, `make test` and `make clean` work, the
build has no warnings, and all 12 tests pass. The work differs from
the plan below in these ways:

- The program doesn't list anything yet. It takes `-d DIR` (and the
  `--help` and `-help` that OCaml's `Arg` adds), checks that the
  directory exists, and exits 2 with a message if it doesn't, if
  given an extra argument, or if given an unknown option. Its `--help`
  already describes the finished program. The other options (`-H`,
  `--rm`, `--verify-only`) come with Phase D1.4.
- `Archive_file` has only `default_dir`, which follows
  `ubase/util.ml`'s `unisonDir`: `$UNISON` if set, even if empty,
  else `$HOME/.unison`.
- The package is `unix` only. `str` isn't needed yet.
- Build output goes in `_build/`, so `src/` holds only sources. The
  makefile uses `/usr/bin/ocamlfind` unless `OCAMLFIND` is given, so a
  loaded opam environment doesn't change the compiler.
- The tests are in `tests/run-tests`, which `make test` runs. Until
  the program lists files, there is nothing to compare its output with,
  so the expected output, `tests/fixtures.expected`, describes the
  fixtures themselves: each file's kind, each archive's format and
  root, and whether its name matches the `md5sum` of its header,
  computed by the shell script, not the program. That checks the
  fixtures, and Phase D1.3 can compare the program's listing with it.
  One fixture hash was also checked with OCaml's `Digest`, the MD5
  that Unison uses.
- The other tests check the program's exit status and messages: for
  `--help`, the fixture directory, `$UNISON`, a missing directory, a
  file given as the directory, an extra argument and an unknown
  option.
- The fixtures also include two names that look like state files but
  aren't: `ar0123` (too short) and an `ar` name in upper case
  hexadecimal. Unison writes lowercase (`Digest.to_hex`).
- `run-tests` makes its directory under `$UNISON_UTILS_TMP`, default
  `/usr/local/sw/tmp`, and removes it on exit.
- Changing `tests/fixtures.expected` to call the mismatched archive
  "hash ok" made the test fail, showing the comparison works.

The plan:

- `GNUmakefile` with `all`, `test` and `clean`. It builds
  `unison-archives` with `ocamlfind ocamlopt -package unix,str
  -linkpkg`, the system OCaml 5.4.0, and warnings on. `dune` isn't
  installed, so it isn't used.
- `src/archive_file.ml` and `src/unison_archives.ml`, with an `.mli`
  for `Archive_file`.
- `tests/make-fixtures`, a script that builds a fixture directory in
  a directory it is given, with archive files for made-up hosts:
  - a star, `central` with `leaf1` and `leaf2`, from both sides;
  - a local disk pair on `central`;
  - a host with a domain, `leaf3.example.org`;
  - format 22 and format 23 archives;
  - an `fp` file with no `ar` file, an `lk` file, an `lk` file with a
    process ID after the hash, and a `tm` file with no `ar` file;
  - an `ar` file whose name doesn't match its header;
  - an `ar` file with a damaged header (no second line);
  - files that aren't state files: `default.prf`, `unison.log`, a
    directory.

  Names are computed with `md5sum` from the headers, as Unison does.
  Each archive gets some binary bytes after the header, including a
  newline and a NUL, to show the program stops reading after line 3.
- `make test` runs the script into a directory under
  `/usr/local/sw/tmp`, runs the program, compares with
  `tests/*.expected`, and removes the directory.

#### Phase D1.2: Reading the state files

Done, 2026-12-11. `Archive_file` names and reads every kind of state
file; `make` has no warnings and all 16 tests pass. Read-only on the
real `~/.unison`, all 47 `ar` headers parse, every hash matches (25
format 22, 22 format 23), all 94 roots have a host, and all 51 `fp`
headers parse. That output isn't kept. The work differs from the plan
below in these ways:

- Roots are split only at a `, ` that is followed by `//`, so a path
  containing `, ` stays whole (fixture: `//central//home/u/a, b` with
  `leaf7`). A root that doesn't start with `//` (a `rootalias`) still
  splits off when the root after it does.
- Only an overlong line 1 or 2 makes an archive unreadable. An overlong
  line 3 is dropped: the archive is still named by its roots, with no
  "written" text and no features. A line of exactly 64 KiB is read.
- Names are matched in lower case only, as Unison writes them
  (`Digest.to_hex`).
- A state-file name that isn't a readable regular file is reported, not
  skipped: a directory, a symbolic link to nothing, a FIFO, or a file
  that can't be opened. Each gets a reason.
- There is a test program, `tests/test_archive_file.ml`, built as
  `_build/test_archive_file`, with four modes: `describe` (one line
  per file, the same as the shell's description, and compared with
  `tests/fixtures.expected`), `details` (every field, compared with
  `tests/details.expected`), `cases` (plants damaged and odd files in
  a directory and prints their details, compared with
  `tests/cases.expected`; skipped as root, which can read a mode-0
  file) and `names` (names, root splitting, hosts and header parsing,
  compared with `tests/names.expected`). Strings over 100 bytes are
  shown shortened in its output.
- The shell description in `run-tests` became strict about names, so
  `ar0123` and the upper case name now show as "other", and it tries
  each place ` synchronizing roots ` occurs, as the program does. The
  shell and the program agree on every fixture.
- New fixtures: `leaf6`, whose root contains ` synchronizing roots `,
  so only the second split gives the right hash, and `leaf7`, synced
  with a `central` root containing `, `.
- Making `hash_matches` always true made all four `Archive_file`
  comparisons fail, showing they work. Doing that also showed that
  the makefile didn't rebuild `unison_archives.cmx` when
  `archive_file.ml` changed (ocamlopt needs the `.cmx` of each module
  used, not only the `.cmi`), which was fixed.

The plan:

In `Archive_file`:

##### D1.2a. Names

Classify a directory entry as `ar`, `tm`, `sc`, `lk` or `fp` followed
by 32 lowercase hexadecimal digits, and for `lk` optionally followed
by digits (a process ID). Return the kind and the hash, or nothing
for any other name.

##### D1.2b. Archive headers

For `ar`, `tm` and `sc` files, read at most three lines, each capped
in length (say 64 KiB) so a damaged file can't make the program read
megabytes looking for a newline. Parse:

- line 1: `Unison archive format ` *n*;
- line 2: `Archive for root ` *thisRoot* ` synchronizing roots `
  *roots*;
- line 3: everything up to the first 0x1E as the "written" text, and
  the rest, split on 0x1E, as the features.

*thisRoot* and *roots* are separated by the text ` synchronizing roots `,
which could in principle occur inside a root's name. Try each place
it occurs, and take the one whose MD5 matches the file's hash. If none
matches, use the first and report the mismatch.

##### D1.2c. Roots and hosts

Split *roots* on `, `. Take a root's host as the text between the
leading `//` and the next `/`. A root that doesn't start with `//`
(possible with `rootalias`) has no host: show it whole, and `-H`
doesn't match it.

##### D1.2d. Other files

For `fp` files, read the first line and keep its format number, for
the listing. `lk` files are only noted, with their size and time.

#### Phase D1.3: The listing

Done, 2026-12-11. `unison-archives` prints the listing; `make` has no
warnings and all 19 tests pass. Read-only on the real `~/.unison` it
listed 47 sets, each with its other root and when it was written, no
mismatches or problems, and the 4 `fp` files with no archive under
"Unknown", in 0.03 seconds. That output isn't kept. The work differs
from the plan below in these ways:

- The grouping is in `Archive_file`, as `group` and the type `set`, so
  Phase D1.4 can choose among sets; the program only prints them.
- The roots are now split beside *thisRoot* rather than at every `, `
  followed by `//` (D1.2). Unison syncs exactly two roots
  (`globals.ml`, the `root` preference), and *thisRoot* is one of
  them, so the other root is whatever is left. That is right however
  either root is written, including a root with no `//` (a
  `rootalias`) and a path containing `, //`. `split_roots` is still
  used if *thisRoot* is at neither end.
- The listing follows D1 Design, with these details:
  - The "Unknown" heading says "no readable archive", because an `ar`
    file with a damaged header goes there too, with its `problem:`
    line.
  - A set with a mismatch says which hash its roots give and that
    Unison never reads the file.
  - A directory with no state files prints `No Unison state files in
    DIR` and exits 0.
- `make-fixtures` sets each file's modification time: an archive's
  from its "Written at" line, in UTC, and its `fp` and `lk` files from
  the archive. `run-tests` runs the program with `TZ=UTC` and compares
  its output with `tests/listing.expected`.
- New fixtures: `Leaf8`, a host in mixed case, and `alias`, a root
  with no host. With only lowercase hosts, sorting by root text gives
  the same order as sorting by host. So a sort that ignored the host
  passed every test until `Leaf8` was added. After that, the listing
  test caught it. Going back to `split_roots` in `parse_header` made
  three tests fail.

The plan:

- Group the files by hash. A group's header comes from its `ar` file,
  else its `tm` file, else its `sc` file. A group with none of these
  goes under "Unknown".
- Print the listing as in D1 Design, with each file's size and
  modification time.
- Check the hash of every header that was read, and mark mismatches.

#### Phase D1.4: Choosing by host, and `--rm`

Done, 2026-12-11. `-H`, `--rm` and `--verify-only` work as in D1
Design, which now has the details below; `make` has no warnings and
all 47 tests pass. The work differs from the plan below in these
ways:

- Host matching is in `Archive_file`, as `host_matches` and
  `matching_hosts`, and `test_archive_file names` checks it.
- Each chosen set says which of its hosts matched (`-H matches ...`),
  in the listing and in the `--rm` comments.
- Files with no readable archive can't be chosen by host, so `-H`
  leaves them out with a two-line note saying how many and to list
  without `-H` to see them.
- A `-H` that matches no host prints `unison-archives: -H HOST matches
  no host in DIR` on standard error and the exit status is 1, so a
  misspelt host isn't taken for "nothing to delete". `-H ""` is
  refused, because it would match hosts starting with `.`.
- `--rm` and `--verify-only` together are refused (exit 2).
- `--rm` output starts with a comment naming the command and the
  directory, and one saying to run the commands only while Unison
  isn't running on this machine. A set's comments include any
  `problem with FILE: why`. A relative `-d` is made absolute.
- `--verify-only` also reports a set whose header came from a `tm` or
  `sc` file, since that means its `ar` file is missing.
- Tests: `-H leaf1` must list exactly the two sets whose hashes the
  shell computes with `md5sum` from leaf1's roots. `-H` with case,
  with a domain, with two hosts, with a prefix of a host (no match)
  and with one host matching nothing are checked. The `--rm -H leaf1`
  output is compared with `tests/rm-leaf1.expected` and then run with
  `sh` on a copy of the fixtures in a directory named `it's $here`,
  and the files left must be exactly the others. `--verify-only` is
  checked on the fixtures (exit 1, `tests/verify.expected`) and on a
  clean directory (exit 0, no output).
- Planted bugs, each caught: `matching_hosts` looking only at
  *thisRoot* failed 11 tests, `shell_quote` not escaping `'` failed
  the two that run the `rm` commands, and `--verify-only` ignoring
  mismatches failed its comparison.
- Read-only on the real `~/.unison`: `--verify-only` reported the 4
  `fp` files with no archive and exit 1. `-H` with this machine's
  host chose all 47 sets and printed 94 `rm` lines (an `ar` and an
  `fp` file for each), all under `~/.unison`. `-H` with one leaf
  host chose its one set (2 `rm` lines). An unknown host gave the
  message and exit 1. None of the output was kept, and none of the
  commands was run.

The plan:

- `-H`, as in D1 Design.
- `--rm`, as in D1 Design. Quote file names with single quotes,
  escaping any single quote inside. Include every file of a selected
  group: `ar`, `fp`, `lk` (with or without a process ID), `tm` and
  `sc`.
- `--verify-only` and its exit status.
- Plant a case for each: a fixture where `-H leaf1` must select the
  `leaf1` archive and the `central` archive that syncs with `leaf1`,
  and nothing else.

#### Phase D1.5: Documentation and checking on the real directory

Done, 2026-12-11. `README.rst` is written and `rst2html
--halt=warning` reports nothing; `make` has no warnings and all 49
tests pass. The work differs from the plan below in these ways:

- `--help` needed no change; the README follows it. Two new tests
  check that the README has `--help`'s usage line and an entry for
  each option `--help` lists. A changed usage line and a renamed
  option entry, planted in the README, each made a test fail.
- The README also has building, the listing and its notes, `--rm`,
  `--verify-only`, and how the files are named. Its examples use the
  fixtures' made-up hosts, not real ones.
- "Reinstalling a machine" says to choose by the reinstalled
  machine's host on both machines: on the central machine, `-H` with
  its own name chooses every set. The messages quoted from Unison
  were checked on 2026-12-11 against `update.ml`
  (`doArchiveCrashRecovery`, the `ignorearchives` preference), and
  that a missing `fp` file is simply made again against `fpcache.ml`
  (`init`).
- The real `~/.unison` on 2026-12-11, read-only: 47 sets (25 in
  format 22, 22 in format 23), each with an `ar` file whose hash
  verified and an `fp` file; 4 `fp` files with no archive, under
  "Unknown"; no `lk`, `tm` or `sc` files; nothing marked as a problem
  or a mismatch. `--verify-only` printed only the 4 `fp` files. The
  directory `tmp` there (Unison's) is ignored, as it should be. The
  output wasn't kept.

The plan:

- `README.rst`: what the program is for, the options, the listing,
  and a "Reinstalling a machine" section: run `unison-archives -H
  host --rm` on the reinstalled machine and on the central machine,
  read the output, run the commands, then sync. Explain the "missing
  on some hosts" message (D1 Background) and `-ignorearchives` as the
  alternative for a single profile.
- `--help` text to match.
- Run on the real `~/.unison` and record here, with the date, how many
  sets and unknown files it found and whether every hash verified.

#### D1 Decisions

The user decided D1's open questions on 2026-12-11:

- The program doesn't delete files itself: there is no `--delete`.
  It only prints `rm` commands (`--rm`), so the user reads exactly
  what will go before anything does, and the program never changes
  the directory.
- The program keeps the name `unison-archives`.
- `-H` matches host names only, not paths. If choosing by path (for
  example a local disk pair like `//central//run/media/u/Backup`) is
  needed later, it will be an enhancement, probably a separate option.

### Development D2: Naming archive files with no `ar` file

Finds which profile an `fp` (or `lk`, `tm`, `sc`) file with no `ar`
file belongs to, by computing the hashes the profiles in `~/.unison`
would give and matching them.

#### D2 Background

On 2026-12-11, four `fp` files in `central`'s `~/.unison` had no `ar`
file (D1 Background). The `fp` file holds no host or root names
(`fpcache.ml`), so the only way to name its host is to compute hashes
from candidate roots, as `archiveHash` does, until one matches. They
are most likely left over from profiles whose archives were deleted,
from archives that couldn't be written, or from roots that have since
changed.

Computing the hash exactly needs Unison's canonical root names, which
depend on:

- the host name (`UNISONLOCALHOSTNAME`, `gethostname()`, or the
  `clientHostName` preference) for local roots, and the remote host as
  written in an `ssh://` or `socket://` root (`clroot.ml`);
- the path made canonical, which for a local root follows symbolic
  links (`fspath.ml`, `canonizeFspath`), and for a remote root is done on the
  remote machine;
- the roots' canonical order (`globals.ml`, `rootsInCanonicalOrder`)
  and `rootalias` (`update.ml`, `root2stringOrAlias`);
- `include` directives in profiles, which can supply the roots.

Checked in the source on 2026-12-11:

- `update.ml`, `storeRootsName`: *roots* is the two roots, each
  written `//`*host*`/`*path* (a local root with this machine's
  host), sorted as plain strings (`compare`) and joined with `, `.
  This root is `//`*host*`/`*path* for the local root
  (`thisRootsGlobalName`). So both orders of a profile's roots give
  the same hash, and a pair of local roots gives two hashes, one for
  each.
- `ubase/prefs.ml`, `readAFile` and `parseLines`: a profile is read a
  line at a time. Blank lines and lines starting with `#` are
  skipped. A line starting `include `, `include? `, `source ` or
  `source? ` reads another file in the directory in its place
  (`include` tries *name* and then *name*`.prf`; the `?` forms
  ignore a missing file). Any other line is *name* `=` *value*, both
  trimmed. Unison has no guard against an include loop; this program
  needs one.
- `clroot.ml`, `parseUri`: a remote root is
  *protocol*`://`[*user*`@`]*host*[`:`*port*]`/`*path*. A *path*
  starting with `/` (written `//` after the host) is absolute;
  otherwise it is relative to the remote home directory.
- `clroot.ml`, `parseRoot`: in `file://`*host*`/`*path* the `/`
  after the host is not part of the path, even with no host, so
  `file:///a` is the relative path `a` and `file:////a` is `/a`.
  Checked by running Unison 2.53.7 on scratch directories with a
  scratch `UNISON` on 2026-12-11: `file:///`*abs* failed with "Cannot
  find canonical name of" *abs* without its leading `/`. The same run
  confirmed the root format: `//central//`*path*, roots sorted.
- `update.ml`, `loadArchiveOnRoot` and `removeArchiveOnRoot`: when
  Unison 2.53 finds no format 23 archive, it reads the format 22 one
  (`archiveName251`) and writes its fingerprint cache under the format
  23 name. Only when a sync finishes does it write the format 23
  archive and delete the format 22 files. So a format 23 `fp` file
  next to a format 22 `ar` file for the same roots is from a run that
  didn't finish, and Unison still reads that `ar` file.

A prototype (not kept) on the real `~/.unison` on 2026-12-11 matched
all four `fp` files with no archive this way: two are format 22 files
from a profile syncing two local disks (two profiles have those
roots), and two are format 23 files from a profile whose archives are
still in format 22, as above. It reproduced 39 of the 47 `ar` files'
hashes from the profiles; the rest are for roots whose paths don't
exist on this machine now, so their canonical form can't be found.

#### D2 Decisions

The user decided D2's open questions on 2026-12-11:

- Host names are not worked out as Unison does on the remote machine.
  The hosts tried are this machine's (`UNISONLOCALHOSTNAME`, else the
  host name), the host written in the profile, and the hosts in `ar`
  headers in the directory that it matches (as `-H` matches). That
  was enough for all four files above.
- A file that no profile matches stays under "Unknown", as in D1.
- Profiles are always read; there is no option to turn it off.

#### D2 Design

- The profiles are the `*.prf` files in the directory. Each one's
  `root` lines are collected, following `include` and `source`. A
  profile with other than two roots is skipped.
- Each root gives candidate names:
  - a local root (a path, or `file://`): the path with symbolic links
    resolved (`realpath`), and the path as written; a relative path
    is taken from `$HOME`. Its host is this machine's.
  - a remote root (`ssh://` or `socket://`): the hosts above; an
    absolute path as written, or a relative one taken from `$HOME`,
    or from the path of a root on that host in an `ar` header that
    ends with it.
- For every combination, each local root as this root, and formats
  22 and 23, the hash is computed and looked up among the sets with
  no readable archive.
- In the listing, a matched set stays under "Unknown", followed by:

  ```
      from profile old-leaf9.prf (computed): //central//home/u syncs with //leaf9//home/u, format 23
  ```

  naming every profile that gives those roots. If the same roots in
  the other format have an `ar` file, a second line says which,
  and that Unison still reads it.
- `--verify-only` adds the profile to the line for each such file.
- `-H` still leaves these files out: their host is a guess.

#### D2 Order

Decided on 2026-12-11. D2.1 and D2.2 are done (2026-12-11), and D2
has no open questions.

#### Phase D2.1: Candidate roots from profiles

Done, 2026-12-11. `src/profile.ml(i)`: `read` and `read_dir` read the
profiles, `parse_root` parses a root, and `candidates` gives every
(this root, roots, format, hash) a profile might have, by the rules
in D2 Design. Differences from the plan:

- An `include` loop is cut off at the file already being read; a test
  under `timeout` proves it ends (without the guard the test program
  ran until killed).
- The hosts of remote roots in `ar` headers are matched one way only
  (each written form, full and short, as a `-H` pattern against the
  header's host): the other way gives nothing more, since the short
  form is among the patterns. A planted change to it failed no test,
  which is how this was found.
- `test_archive_file` gained `parse_root` and `candidates` cases in
  `names`, and a `profiles DIR` command; `tests/profiles.expected`
  holds the fixtures' profiles' roots.

Read the `.prf` files in the directory, following `include` and
`source`, and collect each profile's two `root` lines. For each,
build the canonical names as far as can be done on this machine,
using `ar` headers already in the directory as examples of what the
names look like.

#### Phase D2.2: Matching

Done, 2026-12-11. `unison_archives.ml` computes the candidates only
when there are sets with no header and no `-H`, and adds the "from
profile" lines under "Unknown" and the profile to `--verify-only`'s
lines, as in D2 Design. The second line covers both directions: a
format 23 file next to a format 22 `ar` file ("Unison still reads
it"), and a format 22 file next to a format 23 one ("Unison reads
that and never this").

Fixtures (`make-fixtures`) for: a profile through `include` of a file
named as written, with comments and spaces; two profiles reaching the
same roots through `include` (trying *name*`.prf`) and `source`; a
`user@` and `:port` with a host's short form; a relative remote path
from `$HOME`, and from a header's root; an fp file of each format
beside an `ar` file of the other; and profiles that give nothing (an
include loop, one root, three roots, `ftp://`). `run-tests` adds a
symbolic link relative to `$HOME`, made in its scratch directory.
The orphan fp file stays unnamed. 55 tests pass.

Planted bugs, each caught: no `realpath` (2 tests failed), roots not
sorted (4), no `.prf` fallback for `include` (3), relative paths not
taken from headers (4), only format 23 (4), `user@` kept (4),
`UNISONLOCALHOSTNAME` ignored (2), the second line dropped (1), and
no include-loop guard (the test hangs, so it runs under `timeout`).

On the real `~/.unison` (read-only) on 2026-12-11 all four `fp` files
with no archive were named, as the prototype found, with no hash
mismatches, and `-H`'s output was unchanged.

The README's example header had its roots unsorted; fixed to
`storeRootsName`'s order.

For each candidate, compute the hash for formats 22 and 23, and match
it against the unknown files. Show matches in the listing as "from
profile *name*", marked as computed rather than read.

## Enhancements

### Enhancement E1: A man page for `unison-archives`

#### E1 Background

Asked for on 2026-12-11: `unison-archives` should have a man page
written in mdoc, checked with `mandoc -T lint`. Until then the only
documentation was `README.rst` and `--help`. `mandoc -T lint` reports
messages at level STYLE and worse, and exits 0 only when there are
none (2 for warnings, 3 for errors).

#### E1 Order

E1.1 is done (2026-12-11). E1 has no open questions.

#### Phase E1.1: The man page and its tests

Done, 2026-12-11. `man/unison-archives.1`, in mdoc, has NAME,
SYNOPSIS, DESCRIPTION (with the options), NAMING FILES FROM THE
PROFILES, ENVIRONMENT, FILES, EXIT STATUS, EXAMPLES, SEE ALSO and
CAVEATS, taken from `README.rst` and `--help`.

`run-tests` checks, next to its README checks, that:

- `mandoc -T lint` prints nothing and exits 0;
- the SYNOPSIS, as `mandoc -T ascii` renders it, is `--help`'s usage
  line, ignoring case and with `[-H HOST]...` written the mdoc way,
  `[-H host ...]`;
- each option in `--help` has an `.It Fl` entry.

If `mandoc` is not installed, the first two are skipped with a
message. Planted faults, each caught by its own test: an `.Xr` to a
page that doesn't exist, `...` dropped from the SYNOPSIS, and an
option's `.It` misspelt.

Differences from a first draft, from lint: `.Xr unison 1` is gone,
since Unison installs no man page (SEE ALSO names
`unison -doc all` instead); `rm` is written `.Ic rm`, not
`.Xr rm 1`, since `.Xr` looks the page up in the system's
`mandoc.db`, so the lint result would depend on the machine; and the
`;` between the hash's parts is written `\&;`, since a bare `;` is
an mdoc delimiter and left `.Li` empty. `~` is written `\(ti` so it
renders as a plain tilde. There is no install target, as for the
program.

### Enhancement E2: PDFs of the documentation

#### E2 Background

Asked for on 2026-12-11: a `pdf` target in `GNUmakefile` that builds
`README.pdf` and `unison-archives.1.pdf` in `_build`. Available on
this machine: `rst2latex` (docutils), `pdflatex`, `xelatex`,
`mandoc`, groff 1.25.0 (with a `pdfroff` from groff 1.23, which fails
with it), pandoc 3.14 and podoc 0.3.1 (a subset of pandoc that makes
PDF only through groff); not `rst2pdf`. The README is ASCII, so
`pdflatex` does.

Decided on 2026-12-11, after E2.1: the man page's PDF is made with
groff, since `mandoc -T pdf` is worse than groff's; the README's with
pandoc, through a `PANDOC ?= pandoc` variable so that
`make pdf PANDOC=podoc` uses podoc; `_build` keeps its name.

#### E2 Order

E2.1, E2.2 and E2.3 are done (2026-12-11); E2.2 replaced E2.1's
tools, and E2.3 made podoc the default. E2 has no open questions.

#### Phase E2.1: The `pdf` target

Done, 2026-12-11. `make pdf` runs `rst2latex` and then `pdflatex`
twice (for the PDF's bookmarks) for `_build/README.pdf`, and
`mandoc -T pdf` for `_build/unison-archives.1.pdf`, on letter paper
(`PAPER=a4` for A4); `make clean` removes them with `_build`. What
the README needed:

- `--use-docutils-toc`: its `.. contents:: :local:` is a local table
  of contents, which LaTeX's can't do, and `rst2latex --halt=warning`
  stopped on it.
- `--use-latex-citations --new-column-widths`, docutils 1.0's
  defaults, to silence its warnings that they will change.
- The default text width left 28 lines too wide, the example
  listings mostly. With 1in margins 7 were left, the longest about
  140 characters, so literal blocks are set with `listings`, which
  breaks long lines (`breaklines`), with straight quotes
  (`upquote`), and `\emergencystretch` takes care of the rest:
  `_build/README.log` has no `Overfull` lines.

`make pdf` isn't part of `make test`, since it needs LaTeX.

#### Phase E2.2: pandoc and groff

Done, 2026-12-11. The README goes through `$(PANDOC) -f rst -s --toc`
and the man page through `groff -mdoc -Tpdf -ww`, with `PAPER` given
to both. What was found:

- pandoc's ms output doesn't work with groff 1.25: code is set in the
  font `C`, which groff no longer has (it falls back to Times), and a
  `.pdfbookmark` line is printed as text. So with pandoc the PDF is
  made with LaTeX, its default, and code blocks are set with
  `listings` (`--syntax-highlighting=idiomatic`), breaking long
  lines; `fvextra` isn't installed. pandoc warns that its template
  asks for a newer LaTeX (2026-06-01) than is installed (2025-11-01);
  the PDF is right regardless.
- podoc makes PDF only through ms, so when `PANDOC` names podoc the
  flags are `-t ms` and the paper size for groff. Two faults remain
  in its PDF, both podoc's or ms's: lines of an example too long for
  the page are cut off (no-fill lines aren't broken), and the table
  of contents is at the end (`pdfroff`, which moves it to the front,
  fails here, see Background).
- pandoc ignores `.. contents::`, so `--toc` makes the table of
  contents.
- groff warned about the man page's FILES list,
  `-width "\(ti/.unison/*.prf"`: its mdoc can't measure a width with
  an escape in it. It is now `-width "X/.unison/*.prf"`, the same
  width; `mandoc -T lint` and `groff -ww` are both clean.

#### Phase E2.3: podoc by default

Done, 2026-12-11. Asked for on 2026-12-11: podoc is the default
(`PANDOC ?= podoc`), groff 1.25.0 from
`/usr/local/sw/versions/groff/1.25.0/bin` (`GROFF_BIN`) is used for
both PDFs (put first on `PATH` for podoc, which finds groff there),
and the README's examples are set smaller with raw ms blocks. The
user said the layout can assume 8.5x11 paper. What was done:

- The README's first `.. raw:: ms` block defines `.EX-SIZE PS VS`,
  which saves the `PS` and `VS` registers and sets new ones, and
  `.EX-END`, which restores them; each literal block is between the
  two, at 8/10 points. podoc sets a
  literal block with `.IP`, which takes its size from `PS`.
- The same block sets the page for 8.5x11 with 0.75-inch margins
  (`LL` 7i, `PO` 0.75i, and `.po 0.75i` since the first page has
  already begun at `.TL`); 1-inch margins were tried first.
  podoc's template, like pandoc's, sets `LL` 5.5i with 1.25i margins.
- It names the first page `top` (`.pdfpagename`) and redefines `TC`
  to call `.pdfswitchtopage before top` first, so the table of
  contents is at the front. ms does this itself only with `.RP`,
  which can't be given here: podoc's `.pdfinfo` lines have already
  started the first page.
- The new `TC` doesn't call ms's: that one (`pg@begin 1 i`) has the
  page-number format changed to roman in `pg*end-page`, at the
  `pg@bottom` trap, before the lower `pg*footer` trap prints the last
  page's number, so the last page came out "iv" instead of "4" (the
  same in groff 1.23 through 1.25). The new one calls `.bp` first,
  then sets `%` to 1 in roman and calls ms's `PX` for the contents.
- The blocks are ignored by every other writer; `rst2html`'s output
  is the same as before.

One example line still didn't fit: in the "Unknown" listing, the
program's `these roots' format 22 archive is ...: Unison still reads
it, as a sync in format 23 didn't finish` was 133 characters with its
indent, and at 7 points it ended past the paper's edge. The user
chose to shorten the message (2026-12-11): it is now `these roots'
format 22 archive is FILE, still in use`, and the README explains
why. The longest example line is now 98 characters, so every example
is at 8 points. The README PDF is 5 pages with no groff warnings, and
no text goes past the right margin.

### Enhancement E3: `make install`

#### E3 Background

Asked for on 2026-12-11: `make install` should install under
`~/.local` by default, with a way to choose another destination.
Before this the README said to copy the files by hand.

#### E3 Order

E3.1 is done (2026-12-11). E3 has no open questions.

#### Phase E3.1: `install` and `uninstall`

Done, 2026-12-11. `PREFIX ?= $(HOME)/.local`, `BINDIR ?=
$(PREFIX)/bin` and `MANDIR ?= $(PREFIX)/share/man`, with `DESTDIR`
before them all for staging. `install` puts the program in `BINDIR`
(mode 755) and the man page in `MANDIR/man1` (mode 644), making the
directories; `uninstall` removes the two files. Tested with `DESTDIR`
and `PREFIX` in a scratch directory, not in the real `~/.local`. The
README's Building section describes them.

## Bug Fixes

None yet.
