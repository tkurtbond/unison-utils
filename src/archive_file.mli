(** Naming and reading Unison's state files: the archives ([ar]), new and
    scratch archives ([tm], [sc]), locks ([lk]) and fingerprint caches
    ([fp]) in Unison's directory.

    Based on the Unison 2.53.7 source: [src/update.ml], [src/fpcache.ml],
    [src/lock.ml], [src/common.ml] and [src/ubase/util.ml].  Nothing here
    writes to the directory, and only the text header of a file is read. *)

val default_dir : unit -> string
(** The directory Unison keeps its state files in: [$UNISON] if that is
    set, and [~/.unison] otherwise, as [Util.unisonDir] does on Unix. *)

(** {1 Names} *)

(** The kinds of state file, by their two-letter prefix
    ([update.ml], [archiveName]). *)
type kind =
  | Archive  (** [ar]: the archive. *)
  | New_archive  (** [tm]: the new archive while it is being committed. *)
  | Scratch_archive  (** [sc]: the scratch archive. *)
  | Lock  (** [lk]: the lock. *)
  | Fingerprint_cache  (** [fp]: the fingerprint cache. *)

val prefix : kind -> string
(** The two-letter prefix of a kind: ["ar"], ["tm"], ["sc"], ["lk"] or
    ["fp"]. *)

val kind_order : kind -> int
(** Sorts kinds in the order to list them: [ar], [tm], [sc], [fp], [lk]. *)

type name = {
  kind : kind;
  hash : string;  (** The 32 lowercase hexadecimal digits. *)
  pid : string option;
      (** For a lock, the process ID after the hash, if any: [lock.ml]
          makes the lock under that name first. *)
}

val classify : string -> name option
(** [classify file] is the kind and hash of the file name [file], or
    [None] if it isn't the name of a state file: a prefix and 32
    lowercase hexadecimal digits, with nothing after them except, for a
    lock, the digits of a process ID. *)

(** {1 Archive headers} *)

val archive_hash : this_root:string -> roots:string -> format:string -> string
(** The hash Unison gives an archive ([update.ml], [archiveHash]): the
    MD5, in lowercase hexadecimal, of [this_root;roots;format]. *)

type header = {
  format : string;  (** The archive format, as written: ["23"] or ["22"]. *)
  this_root : string;  (** This machine's root, like [//central//home/u]. *)
  roots_text : string;  (** Every root of the sync, as written. *)
  roots : string list;
      (** [roots_text] split into roots.  Unison syncs exactly two roots
          ([globals.ml]) and [this_root] is one of them, so the split is
          made beside [this_root], whatever the other root contains; only
          if [this_root] isn't at either end is {!split_roots} used. *)
  written : string option;
      (** The third line up to its first 0x1E byte, like [Written at
          2026-12-10 at 20:00:03 - case sensitive mode], or [None] if the
          file has no third line or it is longer than {!max_line}.  Only
          a first or second line that is too long makes the file
          [Unrecognised]. *)
  features : string list;
      (** The features after the 0x1E bytes, like [Sync: ACL]. *)
  computed_hash : string;
      (** The hash the header gives, by {!archive_hash}. *)
  hash_matches : bool;  (** Whether [computed_hash] is the file's hash. *)
}

val parse_header : hash:string -> string list -> (header, string) result
(** [parse_header ~hash lines] parses an archive's first lines (two or
    three, without their newlines), for a file whose name has the hash
    [hash].  Line 2 is split into this root and the roots at each place
    the text [" synchronizing roots "] occurs, and the first split whose
    hash is [hash] is taken; if none is, the first split is taken and
    [hash_matches] is false.  [Error] says why the lines aren't an
    archive header. *)

val split_roots : string -> string list
(** Splits the roots as written in an archive header into roots.  Roots
    are separated by [", "] ([update.ml], [storeRootsName]), but only a
    [", "] followed by ["//"] counts, so that a path containing [", "]
    stays whole.  {!parse_header} uses it only when it can't split
    beside this root. *)

val root_host : string -> string option
(** [root_host root] is the host of a root written [//host/path]
    ([common.ml], [root2string]), or [None] for a root that isn't, as a
    [rootalias] can make. *)

val root_path : string -> string
(** [root_path root] is a root's path, without its [//host/], or the whole
    root if it has no host. *)

(** {1 Reading the directory} *)

val max_line : int
(** The longest header line read, in bytes. *)

(** What was read from a state file. *)
type contents =
  | Archive_header of header  (** An [ar], [tm] or [sc] file. *)
  | Fingerprint_header of string
      (** An [fp] file, with the cache's format, like ["3"]. *)
  | Lock_file  (** An [lk] file.  Its contents aren't read. *)
  | Unrecognised of string
      (** A file that couldn't be read, or whose header isn't what its kind
          should have, with the reason. *)

type entry = {
  file : string;  (** The file's name in the directory. *)
  name : name;
  size : int64;  (** Bytes. *)
  mtime : float;  (** Modification time. *)
  contents : contents;
}

val read_entry : string -> string -> name -> entry
(** [read_entry dir file name] reads the state file [file] in [dir],
    whose name is [name]. *)

val read_dir : string -> entry list
(** [read_dir dir] reads every state file in [dir], sorted by file name.
    Other files are skipped.  A state file that can't be read is
    returned as [Unrecognised].
    @raise Sys_error if [dir] can't be listed. *)

(** {1 Sets} *)

(** The state files that share a hash: the files Unison keeps for one
    root of one sync. *)
type set = {
  set_hash : string;
  header : (entry * header) option;
      (** The header of the set's [ar] file, else of its [tm] file, else of
          its [sc] file, with the file it came from; [None] if none of
          them has one that could be read. *)
  files : entry list;
      (** The files, in the order [ar], [tm], [sc], [fp], [lk] (by
          {!kind_order}), then by name. *)
}

val group : entry list -> set list
(** [group entries] groups state files into sets by hash.  Sets with a
    header come first, sorted by the host of their [this_root] (ignoring
    case), then [this_root], then [roots_text]; a [this_root] with no
    host sorts after those with one.  Sets with no header come last,
    sorted by hash. *)

(** {1 Choosing sets by host} *)

val host_matches : pattern:string -> string -> bool
(** [host_matches ~pattern host] is whether [pattern] names [host]:
    ignoring case, it is the whole of [host], or the part of [host]
    before its first [.], so ["leaf3"] matches ["leaf3.example.org"]. *)

val matching_hosts : string list -> set -> string list
(** [matching_hosts patterns set] is the hosts of the set's roots, this
    root's and the others', that some pattern in [patterns] matches by
    {!host_matches}, without repeats, in the order the roots are
    written with this root first.  A set with no header has no hosts. *)
