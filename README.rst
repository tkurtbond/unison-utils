=================
 unison-utils
=================

Utilities for managing Unison's state directory, ``~/.unison``. So
far there is one, ``unison-archives``.

.. raw:: ms

   .\" For podoc and groff: .EX-SIZE PS VS sets the examples that
   .\" follow in a smaller size, and .EX-END goes back.  .TC is
   .\" moved to the front, before the page named "top" (gropdf).
   .\" The page is 8.5x11 with 0.75-inch margins, wider than podoc's.
   .nr LL 7i
   .nr LT 7i
   .nr FL 7i
   .nr PO 0.75i
   .po 0.75i
   .nr HM 0.75i
   .nr FM 0.75i
   .de EX-SIZE
   .nr EX-PS \\n[PS]
   .nr EX-VS \\n[VS]
   .nr PS \\$1
   .nr VS \\$2
   ..
   .de EX-END
   .nr PS \\n[EX-PS]
   .nr VS \\n[EX-VS]
   ..
   .pdfpagename top
   .\" ms's own TC sets roman numbers before the last page's footer is
   .\" printed, so that page came out "iv"; this ends the page first.
   .de TC
   .pdfswitchtopage before top
   .bp
   .nr % 1
   .af % i
   .PX \\$*
   ..

.. contents::
   :local:


unison-archives
===============

``unison-archives`` lists the archive files in Unison's directory
(``ar*``, ``fp*``, ``lk*``, ``tm*`` and ``sc*``) with the hosts and
roots each one is for. It can also print the ``rm`` commands that
would delete the files for one host. It never changes anything in the
directory itself.

It is for this problem: a machine that syncs with others is
reinstalled from scratch under its old host name, and its old archive
files are still in ``~/.unison``. Unison then sees every file on that
machine as deleted, and by default it propagates the deletions to the
machines it syncs with. Deleting the old archive files first makes the
next sync start from scratch, and that deletes nothing. See
`Reinstalling a machine`_.

It was written against Unison 2.53.7, and it reads archives written
by Unison 2.51 and earlier too.


Building
--------

It needs OCaml with ``ocamlfind`` and the ``unix`` library, and GNU
make. There are no other dependencies.

.. raw:: ms

   .EX-SIZE 8p 10p

::

   make          # builds ./unison-archives
   make test     # runs the tests
   make pdf      # makes _build/README.pdf and _build/unison-archives.1.pdf
   make install  # installs the program and man page under ~/.local
   make clean    # removes the build output

.. raw:: ms

   .EX-END

``make install`` puts ``unison-archives`` in ``~/.local/bin`` and the
man page in ``~/.local/share/man/man1``. ``make install
PREFIX=/usr/local`` installs under ``/usr/local`` instead; ``BINDIR``
and ``MANDIR`` set the two directories separately, and ``DESTDIR``
stages the install under another directory. ``make uninstall``, with
the same settings, removes the two files.

``make pdf`` needs podoc for the README and groff for the man page;
podoc makes the PDF with groff. It uses groff 1.25.0 from
``/usr/local/sw/versions/groff/1.25.0/bin``: set ``GROFF_BIN`` to
use another. ``make pdf PANDOC=pandoc`` uses pandoc and LaTeX (with
the ``listings`` and ``geometry`` packages) for the README instead.
The paper is letter; ``make pdf PAPER=a4`` makes A4.

To read the man page without installing it:

.. raw:: ms

   .EX-SIZE 8p 10p

::

   man -l man/unison-archives.1

.. raw:: ms

   .EX-END


Usage
-----

.. raw:: ms

   .EX-SIZE 8p 10p

::

   unison-archives [-d DIR] [-H HOST]... [--rm | --verify-only]

.. raw:: ms

   .EX-END

``-d DIR``
   The directory to read. The default is ``$UNISON`` if it is set,
   else ``~/.unison``, which is where Unison keeps its files.

``-H HOST``
   List only the sets with a root on *HOST*: this machine's root, or
   the root it syncs with. Case doesn't matter, and *HOST* may be the
   part of a host name before its first dot, so ``-H leaf3`` matches
   ``leaf3.example.org``. A prefix of a host name doesn't match:
   ``-H leaf`` doesn't match ``leaf1``. ``-H`` can be given more than
   once, to choose the sets of several hosts.

``--rm``
   Instead of the listing, print an ``rm`` command for each file of
   the chosen sets. It needs ``-H``, so that it can't print commands
   to delete everything.

``--verify-only``
   Print only problems, one per line. It can't be given with ``--rm``.

``--help``
   Print a summary of the options.

Exit status:

- 0 if all went well;
- 1 if ``--verify-only`` found problems, or if a ``-H HOST`` matched
  no host;
- 2 for a usage error, or a directory that can't be read.


The listing
-----------

Unison keeps a set of files for each root of each sync. They share a
32-digit hash and differ in their first two letters:

======  ==============================================================
``ar``  the archive: what Unison knew about the files after the last
        sync
``fp``  the fingerprint cache
``lk``  a lock, while Unison is running (it may also have the process
        ID on the end)
``tm``  a new archive while it is being written
``sc``  a scratch archive
======  ==============================================================

The listing has one block for each set. Here is one set from each
end of a sync between ``central`` and ``leaf1``, as
``unison-archives -H leaf1`` lists them when the files for both are in
one directory:

.. raw:: ms

   .EX-SIZE 8p 10p

::

   central  //central//home/u
     syncs with  //leaf1//home/u
     format 23, written 2026-12-01 at 10:00:00, case sensitive mode
     -H matches leaf1
     arac5ebccf1269c8a601320991dc8e946b       217  2026-12-01 10:00
     fpac5ebccf1269c8a601320991dc8e946b        58  2026-12-01 10:00

   leaf1  //leaf1//home/u
     syncs with  //central//home/u
     format 23, written 2026-12-01 at 10:00:01, case sensitive mode
     -H matches leaf1
     ar992601c248cce23e7196a07ade5bbda1       215  2026-12-01 10:00
     fp992601c248cce23e7196a07ade5bbda1        58  2026-12-01 10:00
     lk992601c248cce23e7196a07ade5bbda1         0  2026-12-01 10:00
     lk992601c248cce23e7196a07ade5bbda112345    0  2026-12-01 10:00

.. raw:: ms

   .EX-END

The first line is the host and root the set is for: the machine
whose ``~/.unison`` it is in. "syncs with" is the other root of the
sync. The next line is copied from the archive: its format (22 for
Unison 2.51 and earlier, 23 for later versions) and when it was
written. "-H matches" says which host ``-H`` matched. Then come the
set's files, with their sizes in bytes and when they were last
modified, in local time.

Sets are sorted by host, ignoring case, then by root. A root with no
host (one renamed by Unison's ``rootalias`` preference) is listed
under "(no host)", after the hosts.

Some sets have a note:

``header from the tm file: there is no readable ar file``
   The set has no ``ar`` file, so its host and roots come from its
   ``tm`` or ``sc`` file. Unison was probably interrupted while
   writing the archive.

``hash MISMATCH: these roots give ..., so Unison never reads this ar``
   The file's name isn't the hash of the roots in it, so Unison will
   never find it. It is only clutter, and safe to delete.

A file that couldn't be read is followed by a ``problem:`` line
saying why.

Files that have no readable archive with their hash are listed last,
under "Unknown":

.. raw:: ms

   .EX-SIZE 8p 10p

::

   Unknown (no readable archive with this hash)
     fp2bc37d697697a8d9f60ec51aa1b2ad7b        58  2024-01-04 20:55
     fpa72aff7b4568a41c9f448cc8060c48a6        58  2026-09-01 08:00
     lka72aff7b4568a41c9f448cc8060c48a6         0  2026-09-01 08:00
       from profile old-leaf9.prf (computed): //central//home/u syncs with //leaf9//home/u, format 23
     fp303a60aa0c03f96a773b89c681cb3a4f        58  2026-11-30 09:00
       from profile leaf2.prf (computed): //central//home/u syncs with //leaf2//home/u, format 23
       these roots' format 22 archive is arf389d5419c7517d9cb5c8929836b68c1, still in use
     arf03b88f79dd22690ba345dfb9d68b46c        25  2025-02-03 04:05
       problem: there is no second line

.. raw:: ms

   .EX-END

The host and roots are in the archive only, so for an ``fp`` file
with no archive they can't be read. Usually it is left over from a
profile that is no longer used, or from an archive that was deleted
on its own. ``unison-archives`` tries to name such files from the
profiles: see `Naming files from the profiles`_. A "from profile"
line follows the files of a set it names, giving the profile, or
every profile, whose roots give that hash. It is marked "(computed)"
because it is worked out, not read.

Unison 2.53 still reads a format 22 archive, written by Unison 2.51
or earlier, while it has no format 23 one, and it writes its
fingerprint cache under the format 23 name. So a format 23 ``fp``
file next to a format 22 ``ar`` file for the same roots means a sync
didn't finish, and the ``ar`` file is still in use. The second line
in the example says so. The other way round, a format 22 file next
to a format 23 archive is never read.

With ``-H`` the files under "Unknown" are left out, with a note
saying how many: their hosts come only from the profiles, if at all.

Other files in the directory, such as ``unison.log``, are ignored.


Naming files from the profiles
------------------------------

To name a file under "Unknown", ``unison-archives`` reads every
profile (``*.prf``) in the directory, and for each one with two
``root`` lines it computes the hashes Unison could have given its
archives (see `How the files are named`_), looking for the file's
hash. It follows ``include``, ``include?``, ``source`` and
``source?`` lines as Unison does.

The hash depends on how Unison wrote the roots, which can't always be
known on this machine, so several forms of each root are tried:

- a local root (a path, or ``file://``) on this machine's host:
  ``$UNISONLOCALHOSTNAME`` if it is set, otherwise the host name, and
  also the host of each archive's own root in the directory. The
  path is tried with symbolic links resolved, as Unison does, and as
  written. A relative path is taken from ``$HOME``.
- a remote root (``ssh://`` or ``socket://``) on the host as written,
  the part of it before its first dot, and each host in the
  directory's archives that either of those names, as ``-H`` would.
  A relative path is taken from ``$HOME``, and from the path of each
  root on that host in the archives that ends with it.

Each local root is tried as this machine's root, in formats 22 and
23. A file that none of these give stays without a name: for
example, if a root's path no longer exists on this machine and it
went through a symbolic link, or the other machine's home directory
is somewhere else.


Deleting a host's files: ``--rm``
---------------------------------

``unison-archives -H HOST --rm`` prints an ``rm`` command for each file
of the sets that ``-H`` chooses, with comments saying what each set
is for:

.. raw:: ms

   .EX-SIZE 8p 10p

::

   # unison-archives --rm -H 'leaf1', for /home/u/.unison
   # Run these only while Unison isn't running on this machine.

   # central  //central//home/u
   #   syncs with  //leaf1//home/u
   #   -H matches leaf1
   rm -- '/home/u/.unison/arac5ebccf1269c8a601320991dc8e946b'
   rm -- '/home/u/.unison/fpac5ebccf1269c8a601320991dc8e946b'

.. raw:: ms

   .EX-END

The file names are absolute and quoted for the shell, so the output
can be saved, read, and run with ``sh``. Every file of a set goes:
``ar``, ``fp``, ``lk``, ``tm`` and ``sc``. Unison makes a new
fingerprint cache when it is missing, and the ``fp`` file is no use
without its archive.

Read the commands before running them. Run them only while Unison
isn't running on the machine, because Unison holds the ``lk`` file
while it runs.


Checking: ``--verify-only``
---------------------------

``unison-archives --verify-only`` prints a line for each problem, as
*file*: *what's wrong*, and nothing if there are none. The problems
are:

- an archive whose name isn't the hash of its roots;
- a set with no readable ``ar`` file (its header came from a ``tm``
  or ``sc`` file);
- a file with no readable archive with its hash, followed by
  ``(from profile NAME, computed)`` if a profile names it;
- a file that couldn't be read.

The exit status is 1 if there are any problems, so it can be used in
a script.


Reinstalling a machine
======================

Suppose ``leaf1`` syncs with the central machine ``central``, and
``leaf1`` is reinstalled under the same host name, with its old
``~/.unison`` restored. Before syncing again:

1. Make sure Unison isn't running on either machine.

2. On ``leaf1``, run:

   .. raw:: ms

      .EX-SIZE 8p 10p

   ::

      unison-archives -H leaf1 --rm > rm-archives

   .. raw:: ms

      .EX-END

   On ``leaf1`` every set has a root on ``leaf1``, so this chooses
   all of them, and that is what you want: every archive there is
   stale. Read ``rm-archives``, then run it with ``sh rm-archives``.

3. On ``central``, do the same with ``-H leaf1``. This chooses only
   ``central``'s sets that sync with ``leaf1``. Use ``leaf1``'s name
   here, not ``central``'s: ``-H central`` would choose every set on
   ``central``.

4. Sync. Unison finds no archive on either machine and starts from
   scratch. A file on only one side is copied to the other, and a
   file that differs is a conflict for you to resolve. Nothing is
   deleted.

If you delete the archive on only one of the machines, Unison doesn't
sync. It stops with:

.. raw:: ms

   .EX-SIZE 8p 10p

::

   Warning: inconsistent state.
   The archive file is missing on some hosts.
   For safety, the remaining copies should be deleted.

.. raw:: ms

   .EX-END

followed by a line for each archive saying "should be DELETED" or "is
MISSING". This is safe: delete the archives it names and run it again.
(The message comes from ``doArchiveCrashRecovery`` in Unison's
``update.ml``.)

For a single profile, ``unison -ignorearchives`` gets the same result
for one run without deleting anything: Unison ignores the existing
archives and behaves as though it were being run for the first time
on these replicas. ``unison-archives`` is for finding every archive for a
host, and for clearing out the old files.

If ``leaf1`` also syncs with machines other than ``central``, run step
3 on each of them.


How the files are named
=======================

Unison 2.53.7 names a set's files by the MD5 hash, in hexadecimal, of

   *thisRoot*\ ``;``\ *roots*\ ``;``\ *format*

where *thisRoot* is this machine's root, *roots* is both roots of the
sync, sorted as plain text and joined with ``,`` and a space, and
*format* is 23 (22 for archives written by Unison 2.51 and earlier).
A root is written ``//``\ *host*\ ``/``\ *path*, so
``//leaf1//home/u`` is ``/home/u`` on ``leaf1``. The host is the
machine's name as Unison sees it: ``$UNISONLOCALHOSTNAME`` if that is
set, otherwise the host name.

An archive starts with three lines of text, which is all
``unison-archives`` reads:

.. raw:: ms

   .EX-SIZE 8p 10p

::

   Unison archive format 23
   Archive for root //leaf1//home/u synchronizing roots //central//home/u, //leaf1//home/u
   Written at 2026-12-01 at 10:00:01 - case sensitive mode

.. raw:: ms

   .EX-END

The program reads *thisRoot* and *roots* from the second line,
computes the hash, and checks that it is the file's name. A
fingerprint cache holds no host or root names, so its host is known
only from the archive with the same hash.

Each sync has a set of files at each end: the one in ``central``'s
directory has ``central``'s root as *thisRoot*, and the one in
``leaf1``'s has ``leaf1``'s. Both list the same roots, so their hashes
differ.
