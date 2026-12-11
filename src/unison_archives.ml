(* unison-archives: list the archive files in Unison's directory with the
   hosts and roots they are for.  See PLAN.md, Development D1.

   Phase D1.3 made the listing, and Phase D1.4 the options -H, --rm and
   --verify-only.  Development D2 names files with no readable archive
   from the profiles. *)

open Archive_file

let program = "unison-archives"

let usage =
  Printf.sprintf
    "Usage: %s [-d DIR] [-H HOST]... [--rm | --verify-only]\n\
     \n\
     List the archive files in Unison's directory (ar*, fp*, lk*, tm*,\n\
     sc*) with the hosts and roots they are for.  Nothing in the\n\
     directory is changed.\n\
     \n\
     The files are listed in sets, one for each archive: the files with\n\
     the same hash, which Unison keeps for one root of one sync.  Each\n\
     set shows this machine's host and root, the roots it syncs with,\n\
     the archive's format and when it was written, and each file's\n\
     size and modification time.  Files with no readable archive are\n\
     listed last, under \"Unknown\", with the profiles (*.prf in the\n\
     directory) whose roots would give their hash, if any do.\n\
     \n\
     -H HOST chooses the sets with a root on HOST: this machine's root or\n\
     the one it syncs with.  Case is ignored, and HOST may be the part of\n\
     a host name before its first dot.  With --rm, the program prints\n\
     rm commands for every file of the chosen sets instead of listing\n\
     them; it deletes nothing itself.\n\
     \n\
     Exit status: 0 if all is well; 1 if --verify-only found problems or\n\
     an -H HOST matched no host; 2 for a usage error or a directory that\n\
     can't be read.\n\
     \n\
     Options:"
    program

(* Report an error on standard error and exit with status 2. *)
let fail fmt =
  Printf.ksprintf
    (fun msg ->
      Printf.eprintf "%s: %s\n" program msg;
      exit 2)
    fmt

let printf = Printf.printf

(* The index of the first occurrence of [sub] in [s] at or after [from]. *)
let rec find_sub s sub from =
  let n = String.length sub in
  if from + n > String.length s then None
  else if String.sub s from n = sub then Some from
  else find_sub s sub (from + 1)

(* "Written at 2026-12-01 at 10:00:00 - case sensitive mode" becomes
   "written 2026-12-01 at 10:00:00, case sensitive mode" (update.ml,
   storeArchiveLocal).  Any other text is shown as it is. *)
let describe_written w =
  let start = "Written at " in
  let n = String.length start in
  if String.length w >= n && String.sub w 0 n = start then
    match find_sub w " - " n with
    | Some i ->
        Printf.sprintf "written %s, %s" (String.sub w n (i - n))
          (String.sub w (i + 3) (String.length w - i - 3))
    | None -> w
  else w

let format_time t =
  let tm = Unix.localtime t in
  Printf.sprintf "%04d-%02d-%02d %02d:%02d" (tm.Unix.tm_year + 1900)
    (tm.Unix.tm_mon + 1) tm.Unix.tm_mday tm.Unix.tm_hour tm.Unix.tm_min

(* The roots of a sync other than this root: the first occurrence of this
   root is left out.  If this root isn't among them, all are shown. *)
let other_roots h =
  let rec drop = function
    | [] -> None
    | r :: rest when r = h.this_root -> Some rest
    | r :: rest -> Option.map (fun rest -> r :: rest) (drop rest)
  in
  match drop h.roots with Some others -> others | None -> h.roots

(* The widths of the name and size columns, the same for every file. *)
type widths = { name_width : int; size_width : int }

let widths_of entries =
  List.fold_left
    (fun w e ->
      {
        name_width = max w.name_width (String.length e.file);
        size_width = max w.size_width (String.length (Int64.to_string e.size));
      })
    { name_width = 0; size_width = 0 }
    entries

let print_file w e =
  printf "  %-*s  %*Ld  %s\n" w.name_width e.file w.size_width e.size
    (format_time e.mtime);
  match e.contents with
  | Unrecognised why -> printf "    problem: %s\n" why
  | Archive_header _ | Fingerprint_header _ | Lock_file -> ()

(* The line above a set in the listing, and in a comment in --rm's
   output: this root's host and this root. *)
let set_title h =
  Printf.sprintf "%s  %s"
    (Option.value (root_host h.this_root) ~default:"(no host)")
    h.this_root

let mismatch_text source h =
  Printf.sprintf "hash MISMATCH: these roots give %s, so Unison never reads this %s"
    h.computed_hash (prefix source.name.kind)

let print_set w ~matched s (source, h) =
  printf "%s\n" (set_title h);
  List.iter (printf "  syncs with  %s\n") (other_roots h);
  printf "  format %s%s\n" h.format
    (match h.written with
    | Some written -> ", " ^ describe_written written
    | None -> "");
  if source.name.kind <> Archive then
    printf "  header from the %s file: there is no readable ar file\n"
      (prefix source.name.kind);
  if not h.hash_matches then printf "  %s\n" (mismatch_text source h);
  if matched <> [] then printf "  -H matches %s\n" (String.concat ", " matched);
  List.iter (print_file w) s.files

(* What was chosen: the sets with a header, each with the hosts -H
   matched in it (none without -H), and the sets with no header. *)
type choice = {
  known : (set * (entry * header) * string list) list;
  unknown : set list;
  unknown_left_out : int;
      (** Files of sets with no header, left out because -H was given. *)
  computed : (string, Profile.candidate list) Hashtbl.t;
      (** For each hash of a set in [unknown], the profiles' candidates
          that give it (see PLAN.md, D2 Design). *)
  ar_sets : (string, set) Hashtbl.t;
      (** The sets with an [ar] file's header, by hash. *)
}

(* The hosts that might be this machine's in a root: [os.ml],
   [myCanonicalHostName], and the hosts of this root in the headers. *)
let this_hosts sets =
  let own =
    match Sys.getenv_opt "UNISONLOCALHOSTNAME" with
    | Some h when h <> "" -> h
    | _ -> Unix.gethostname ()
  in
  own
  :: List.filter_map
       (fun s -> Option.bind s.header (fun (_, h) -> root_host h.this_root))
       sets

(* The candidates of every profile in [dir] whose hash is one of
   [hashes], by hash. *)
let compute_unknown dir sets hashes =
  let table = Hashtbl.create 16 in
  if hashes <> [] then begin
    let profiles = try Profile.read_dir dir with Sys_error _ -> [] in
    let known_roots =
      List.concat_map
        (fun s -> match s.header with Some (_, h) -> h.roots | None -> [])
        sets
    in
    let this_hosts = this_hosts sets and home = Sys.getenv_opt "HOME" in
    List.iter
      (fun p ->
        List.iter
          (fun (c : Profile.candidate) ->
            if List.mem c.hash hashes then
              Hashtbl.replace table c.hash
                (Option.value (Hashtbl.find_opt table c.hash) ~default:[]
                @ [ c ]))
          (Profile.candidates ~this_hosts ~known_roots ~home p))
      profiles
  end;
  table

let choose dir patterns sets =
  let with_header, without =
    List.partition (fun s -> Option.is_some s.header) sets
  in
  let known =
    List.filter_map
      (fun s ->
        match s.header with
        | None -> None
        | Some header ->
            if patterns = [] then Some (s, header, [])
            else
              match matching_hosts patterns s with
              | [] -> None
              | matched -> Some (s, header, matched))
      with_header
  in
  let ar_sets = Hashtbl.create 64 in
  List.iter
    (fun s ->
      match s.header with
      | Some (source, _) when source.name.kind = Archive ->
          Hashtbl.replace ar_sets s.set_hash s
      | Some _ | None -> ())
    sets;
  if patterns = [] then
    {
      known;
      unknown = without;
      unknown_left_out = 0;
      computed =
        compute_unknown dir sets (List.map (fun s -> s.set_hash) without);
      ar_sets;
    }
  else
    {
      known;
      unknown = [];
      unknown_left_out =
        List.fold_left (fun n s -> n + List.length s.files) 0 without;
      computed = Hashtbl.create 1;
      ar_sets;
    }

(* The profiles whose candidates give [hash], as text, with the first
   of the candidates. *)
let computed_for c hash =
  match Hashtbl.find_opt c.computed hash with
  | None | Some [] -> None
  | Some (first :: _ as cands) ->
      let names =
        List.sort_uniq compare
          (List.map (fun (cand : Profile.candidate) -> cand.profile) cands)
      in
      Some
        ( Printf.sprintf "%s %s"
            (if List.length names = 1 then "profile" else "profiles")
            (String.concat ", " names),
          first )

(* The lines under an unknown set that a profile names. *)
let computed_lines c s =
  match computed_for c s.set_hash with
  | None -> []
  | Some (profiles, cand) ->
      let others =
        List.filter (fun r -> r <> cand.this_root)
          (split_roots cand.roots_text)
      in
      let first =
        Printf.sprintf "from %s (computed): %s syncs with %s, format %s"
          profiles cand.this_root
          (String.concat ", " (if others = [] then [ cand.this_root ] else others))
          cand.format
      in
      let other_format = if cand.format = "23" then "22" else "23" in
      let other_hash =
        archive_hash ~this_root:cand.this_root ~roots:cand.roots_text
          ~format:other_format
      in
      let second =
        match Hashtbl.find_opt c.ar_sets other_hash with
        | None -> []
        | Some o -> (
            match List.find_opt (fun e -> e.name.kind = Archive) o.files with
            | None -> []
            | Some ar ->
                if cand.format = "23" then
                  [
                    Printf.sprintf
                      "these roots' format 22 archive is %s: Unison still \
                       reads it, as a sync in format 23 didn't finish"
                      ar.file;
                  ]
                else
                  [
                    Printf.sprintf
                      "these roots' format 23 archive is %s: Unison reads \
                       that and never this"
                      ar.file;
                  ])
      in
      first :: second

let left_out_lines n =
  let one = n = 1 in
  [
    Printf.sprintf "%d %s with no readable archive %s left out: -H can't choose %s."
      n
      (if one then "file" else "files")
      (if one then "is" else "are")
      (if one then "it" else "them");
    Printf.sprintf "List without -H to see %s." (if one then "it" else "them");
  ]

let print_listing c =
  let files =
    List.concat_map (fun (s, _, _) -> s.files) c.known
    @ List.concat_map (fun s -> s.files) c.unknown
  in
  let w = widths_of files in
  let first = ref true in
  let block f =
    if not !first then print_newline ();
    first := false;
    f ()
  in
  List.iter
    (fun (s, header, matched) -> block (fun () -> print_set w ~matched s header))
    c.known;
  if c.unknown <> [] then
    block (fun () ->
        printf "Unknown (no readable archive with this hash)\n";
        List.iter
          (fun s ->
            List.iter (print_file w) s.files;
            List.iter (printf "    %s\n") (computed_lines c s))
          c.unknown);
  if c.unknown_left_out > 0 then
    block (fun () ->
        List.iter (printf "%s\n") (left_out_lines c.unknown_left_out))

(* --rm *)

(* [s] quoted for the shell: in single quotes, with each single quote in
   it written as '\''. *)
let shell_quote s =
  let b = Buffer.create (String.length s + 2) in
  Buffer.add_char b '\'';
  String.iter
    (fun c -> if c = '\'' then Buffer.add_string b "'\\''" else Buffer.add_char b c)
    s;
  Buffer.add_char b '\'';
  Buffer.contents b

let absolute dir =
  if Filename.is_relative dir then Filename.concat (Sys.getcwd ()) dir else dir

(* A comment line for the shell: a newline in a root mustn't end it. *)
let comment text =
  printf "# %s\n"
    (String.map (fun c -> if c = '\n' || c = '\r' then ' ' else c) text)

let print_rm patterns dir c =
  let dir = absolute dir in
  comment
    (Printf.sprintf "unison-archives --rm%s, for %s"
       (String.concat "" (List.map (fun p -> " -H " ^ shell_quote p) patterns))
       dir);
  comment "Run these only while Unison isn't running on this machine.";
  List.iter
    (fun (s, (source, h), matched) ->
      print_newline ();
      comment (set_title h);
      List.iter (fun r -> comment ("  syncs with  " ^ r)) (other_roots h);
      if not h.hash_matches then comment ("  " ^ mismatch_text source h);
      comment ("  -H matches " ^ String.concat ", " matched);
      List.iter
        (fun e ->
          (match e.contents with
          | Unrecognised why -> comment (Printf.sprintf "  problem with %s: %s" e.file why)
          | Archive_header _ | Fingerprint_header _ | Lock_file -> ());
          printf "rm -- %s\n" (shell_quote (Filename.concat dir e.file)))
        s.files)
    c.known;
  if c.unknown_left_out > 0 then begin
    print_newline ();
    List.iter comment (left_out_lines c.unknown_left_out)
  end

(* --verify-only *)

(* The problems, one line each: "FILE: problem". *)
let problems c sets =
  List.concat_map
    (fun s ->
      let unreadable =
        List.filter_map
          (fun e ->
            match e.contents with
            | Unrecognised why -> Some (e.file, why)
            | Archive_header _ | Fingerprint_header _ | Lock_file -> None)
          s.files
      in
      let others =
        match s.header with
        | Some (source, h) ->
            (if h.hash_matches then [] else [ (source.file, mismatch_text source h) ])
            @
            if source.name.kind <> Archive then
              [ (source.file, "there is no readable ar file with this hash") ]
            else []
        | None ->
            List.filter_map
              (fun e ->
                match e.contents with
                | Unrecognised _ -> None
                | Archive_header _ | Fingerprint_header _ | Lock_file ->
                    Some
                      ( e.file,
                        "there is no readable archive with this hash"
                        ^
                        match computed_for c s.set_hash with
                        | Some (profiles, _) ->
                            Printf.sprintf " (from %s, computed)" profiles
                        | None -> "" ))
              s.files
      in
      List.sort compare (unreadable @ others))
    sets

let print_problems c =
  let sets = List.map (fun (s, _, _) -> s) c.known @ c.unknown in
  let found = problems c sets in
  List.iter (fun (file, problem) -> printf "%s: %s\n" file problem) found;
  if c.unknown_left_out > 0 then
    List.iter (printf "%s\n") (left_out_lines c.unknown_left_out);
  found <> []

type mode = Listing | Rm | Verify_only

let () =
  let dir = ref None and patterns = ref [] in
  let rm = ref false and verify_only = ref false in
  let spec =
    Arg.align
      [
        ( "-d",
          Arg.String (fun d -> dir := Some d),
          "DIR The directory to read (default $UNISON, else ~/.unison)" );
        ( "-H",
          Arg.String
            (fun h ->
              if h = "" then fail "-H needs a host name";
              patterns := !patterns @ [ h ]),
          "HOST Only the sets with a root on HOST (may be repeated)" );
        ( "--rm",
          Arg.Set rm,
          " Print rm commands for the chosen sets' files instead (needs -H)" );
        ( "--verify-only",
          Arg.Set verify_only,
          " Print only problems; exit status 1 if there are any" );
      ]
  in
  Arg.parse spec
    (fun arg -> fail "unexpected argument %S; see --help" arg)
    usage;
  let mode =
    match (!rm, !verify_only) with
    | true, true -> fail "--rm and --verify-only can't be used together"
    | true, false ->
        if !patterns = [] then
          fail "--rm needs -H HOST, so that it can't delete every archive";
        Rm
    | false, true -> Verify_only
    | false, false -> Listing
  in
  let dir =
    match !dir with Some d -> d | None -> Archive_file.default_dir ()
  in
  (match Sys.is_directory dir with
  | true -> ()
  | false -> fail "%s is not a directory" dir
  | exception Sys_error msg -> fail "%s" msg);
  let entries = try read_dir dir with Sys_error msg -> fail "%s" msg in
  let c = choose dir !patterns (group entries) in
  let unmatched =
    List.filter
      (fun pattern ->
        not
          (List.exists
             (fun (_, _, matched) ->
               List.exists (fun host -> host_matches ~pattern host) matched)
             c.known))
      !patterns
  in
  let problems_found =
    match mode with
    | Listing ->
        if entries = [] then printf "No Unison state files in %s\n" dir
        else print_listing c;
        false
    | Rm ->
        print_rm !patterns dir c;
        false
    | Verify_only -> print_problems c
  in
  List.iter
    (fun pattern ->
      Printf.eprintf "%s: -H %s matches no host in %s\n" program pattern dir)
    unmatched;
  exit (if problems_found || unmatched <> [] then 1 else 0)
