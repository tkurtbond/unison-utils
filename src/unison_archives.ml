(* unison-archives: list the archive files in Unison's directory with the
   hosts and roots they are for.  See PLAN.md, Development D1.

   Phase D1.3: the listing.  The choosing options (-H, --rm,
   --verify-only) come with Phase D1.4. *)

open Archive_file

let program = "unison-archives"

let usage =
  Printf.sprintf
    "Usage: %s [-d DIR]\n\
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
     listed last, under \"Unknown\".\n\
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

let print_set w s (source, h) =
  printf "%s  %s\n"
    (Option.value (root_host h.this_root) ~default:"(no host)")
    h.this_root;
  List.iter (printf "  syncs with  %s\n") (other_roots h);
  printf "  format %s%s\n" h.format
    (match h.written with
    | Some written -> ", " ^ describe_written written
    | None -> "");
  if source.name.kind <> Archive then
    printf "  header from the %s file: there is no readable ar file\n"
      (prefix source.name.kind);
  if not h.hash_matches then
    printf
      "  hash MISMATCH: these roots give %s, so Unison never reads this %s\n"
      h.computed_hash (prefix source.name.kind);
  List.iter (print_file w) s.files

let list dir =
  let entries =
    try read_dir dir with Sys_error msg -> fail "%s" msg
  in
  if entries = [] then printf "No Unison state files in %s\n" dir
  else
    let w = widths_of entries in
    let sets = group entries in
    let known, unknown =
      List.partition (fun s -> Option.is_some s.header) sets
    in
    let first = ref true in
    let block f =
      if not !first then print_newline ();
      first := false;
      f ()
    in
    List.iter
      (fun s ->
        match s.header with
        | Some header -> block (fun () -> print_set w s header)
        | None -> ())
      known;
    if unknown <> [] then
      block (fun () ->
          printf "Unknown (no readable archive with this hash)\n";
          List.iter (fun s -> List.iter (print_file w) s.files) unknown)

let () =
  let dir = ref None in
  let spec =
    Arg.align
      [
        ( "-d",
          Arg.String (fun d -> dir := Some d),
          "DIR The directory to read (default $UNISON, else ~/.unison)" );
      ]
  in
  Arg.parse spec
    (fun arg -> fail "unexpected argument %S; see --help" arg)
    usage;
  let dir =
    match !dir with Some d -> d | None -> Archive_file.default_dir ()
  in
  (match Sys.is_directory dir with
  | true -> ()
  | false -> fail "%s is not a directory" dir
  | exception Sys_error msg -> fail "%s" msg);
  list dir
