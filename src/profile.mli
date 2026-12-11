(** Reading Unison's profiles ([*.prf]) for their roots, and computing
    the hashes of the archives they would give, to name state files that
    have no readable archive.  See PLAN.md, Development D2.

    Based on the Unison 2.53.7 source: [src/ubase/prefs.ml] ([readAFile],
    [parseLines]), [src/clroot.ml] ([parseUri]) and [src/update.ml]
    ([storeRootsName], [thisRootsGlobalName], [archiveHash]).  Nothing
    here writes to the directory. *)

(** {1 Profiles} *)

type t = {
  file : string;  (** The profile's file name, like ["default.prf"]. *)
  roots : string list;
      (** The values of its [root] lines, in order, including those in
          files it includes. *)
}

val read : string -> string -> t
(** [read dir file] reads the profile [file] in [dir], following
    [include], [include?], [source] and [source?] lines as
    [prefs.ml] does: [include name] reads [name] in [dir] if it exists,
    else [name.prf].  A file that can't be read, or that is already being
    read (an include loop), adds no roots. *)

val read_dir : string -> t list
(** [read_dir dir] reads every [*.prf] file in [dir], sorted by name.
    @raise Sys_error if [dir] can't be listed. *)

(** {1 Roots} *)

(** A root as written in a profile. *)
type root =
  | Local of string  (** A path on this machine. *)
  | Remote of { host : string; path : string }
      (** A root on [host].  [path] is as written after the [/] that ends
          the host: it starts with [/] if it is absolute, and is otherwise
          relative to the remote home directory. *)

val parse_root : string -> root option
(** [parse_root text] parses a root as [clroot.ml] does: [ssh://],
    [socket://] (and the old [rsh://] and [unison://]) give a remote
    root, with any [user@] and [:port] dropped; [file://] and a root
    with no protocol give a local one.  As in Unison, the [/] after
    [file://] ends the (empty) host, so [file:///a] is the relative path
    [a] and [file:////a] is [/a].  [None] for an unknown
    protocol or a remote root with no host. *)

(** {1 Candidate archives} *)

type candidate = {
  profile : string;  (** The profile's file name. *)
  this_root : string;  (** Like [//central//home/u]. *)
  roots_text : string;  (** Both roots, sorted and joined with [", "]. *)
  format : string;  (** ["22"] or ["23"]. *)
  hash : string;  (** {!Archive_file.archive_hash} of the above. *)
}

val candidates :
  this_hosts:string list ->
  known_roots:string list ->
  home:string option ->
  t ->
  candidate list
(** [candidates ~this_hosts ~known_roots ~home profile] is every archive
    the profile might have, if it has exactly two roots; otherwise none.

    - A local root's host is each of [this_hosts].  Its paths are the path
      with symbolic links resolved, if that can be done here, and the path
      as written; a relative path is taken from [home].
    - A remote root's hosts are the host as written, the part before its
      first [.], and each host of [known_roots] that either of those
      matches by {!Archive_file.host_matches}.  An absolute path is used as
      written; a relative one is taken from [home], and from the path of
      each root in [known_roots] on that host that ends with [/] and it.
    - Paths lose any trailing [/].  Each local root in turn is this root,
      and each is tried with formats 22 and 23.

    Candidates with the same hash appear once. *)
