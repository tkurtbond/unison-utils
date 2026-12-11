(* Naming and reading Unison's state files.  See archive_file.mli. *)

let default_dir () =
  match Sys.getenv_opt "UNISON" with
  | Some dir -> dir
  | None ->
      let home =
        match Sys.getenv_opt "HOME" with
        | Some home when home <> "" -> home
        | _ -> (Unix.getpwuid (Unix.getuid ())).Unix.pw_dir
      in
      Filename.concat home ".unison"

(* Names *)

type kind = Archive | New_archive | Scratch_archive | Lock | Fingerprint_cache

let prefix = function
  | Archive -> "ar"
  | New_archive -> "tm"
  | Scratch_archive -> "sc"
  | Lock -> "lk"
  | Fingerprint_cache -> "fp"

let kind_order = function
  | Archive -> 0
  | New_archive -> 1
  | Scratch_archive -> 2
  | Fingerprint_cache -> 3
  | Lock -> 4

let kind_of_prefix = function
  | "ar" -> Some Archive
  | "tm" -> Some New_archive
  | "sc" -> Some Scratch_archive
  | "lk" -> Some Lock
  | "fp" -> Some Fingerprint_cache
  | _ -> None

type name = { kind : kind; hash : string; pid : string option }

let hash_length = 32
let is_lower_hex = function '0' .. '9' | 'a' .. 'f' -> true | _ -> false
let is_digit = function '0' .. '9' -> true | _ -> false

let classify file =
  let len = String.length file in
  if len < 2 + hash_length then None
  else
    match kind_of_prefix (String.sub file 0 2) with
    | None -> None
    | Some kind ->
        let hash = String.sub file 2 hash_length in
        let rest = String.sub file (2 + hash_length) (len - 2 - hash_length) in
        if not (String.for_all is_lower_hex hash) then None
        else if rest = "" then Some { kind; hash; pid = None }
        else if kind = Lock && String.for_all is_digit rest then
          Some { kind; hash; pid = Some rest }
        else None

(* Archive headers *)

let archive_hash ~this_root ~roots ~format =
  Digest.to_hex (Digest.string (this_root ^ ";" ^ roots ^ ";" ^ format))

type header = {
  format : string;
  this_root : string;
  roots_text : string;
  roots : string list;
  written : string option;
  features : string list;
  computed_hash : string;
  hash_matches : bool;
}

let drop_prefix ~prefix s =
  let n = String.length prefix in
  String.sub s n (String.length s - n)

(* [sub s i n] is whether [sub] occurs in [s] at index [i]. *)
let occurs_at sub s i =
  let n = String.length sub in
  i >= 0 && i + n <= String.length s && String.sub s i n = sub

(* Every index at which [sub] occurs in [s], in order. *)
let occurrences sub s =
  List.filter (occurs_at sub s) (List.init (String.length s) Fun.id)

(* A line, shortened for a message. *)
let quote_line line =
  let max = 60 in
  if String.length line <= max then Printf.sprintf "%S" line
  else Printf.sprintf "%S..." (String.sub line 0 max)

let split_roots text =
  let sep = ", " in
  let n = String.length sep in
  let cuts =
    List.filter (fun i -> occurs_at "//" text (i + n)) (occurrences sep text)
  in
  let rec pieces start = function
    | [] -> [ String.sub text start (String.length text - start) ]
    | i :: rest -> String.sub text start (i - start) :: pieces (i + n) rest
  in
  pieces 0 cuts

(* Unison syncs exactly two roots (globals.ml, the root preference), and
   this root is one of them, so the other is what is left when this root
   and the ", " beside it are taken off either end.  That holds whatever
   the other root contains. *)
let roots_around ~this_root text =
  let sep = ", " in
  if String.starts_with ~prefix:(this_root ^ sep) text then
    [ this_root; drop_prefix ~prefix:(this_root ^ sep) text ]
  else if String.ends_with ~suffix:(sep ^ this_root) text then
    [
      String.sub text 0
        (String.length text - String.length sep - String.length this_root);
      this_root;
    ]
  else split_roots text

let root_host root =
  if not (String.starts_with ~prefix:"//" root) then None
  else
    let rest = drop_prefix ~prefix:"//" root in
    match String.index_opt rest '/' with
    | Some i when i > 0 -> Some (String.sub rest 0 i)
    | _ -> None

let root_path root =
  match root_host root with
  | None -> root
  | Some host -> drop_prefix ~prefix:("//" ^ host ^ "/") root

let format_prefix = "Unison archive format "
let roots_prefix = "Archive for root "
let roots_separator = " synchronizing roots "

(* The format number from a line [prefix ^ N]. *)
let parse_format ~prefix line =
  if not (String.starts_with ~prefix line) then
    Error
      (Printf.sprintf "the first line %s isn't %S" (quote_line line)
         (prefix ^ "N"))
  else
    let format = drop_prefix ~prefix line in
    if format <> "" && String.for_all is_digit format then Ok format
    else
      Error
        (Printf.sprintf "the first line %s has no format number"
           (quote_line line))

(* The third line: the "written" text, then features after 0x1E bytes. *)
let parse_written line =
  match String.split_on_char '\030' line with
  | written :: features -> (written, List.filter (fun f -> f <> "") features)
  | [] -> (line, []) (* split_on_char never returns [] *)

let parse_header ~hash lines =
  match lines with
  | [] -> Error "the file is empty"
  | [ _ ] -> Error "there is no second line"
  | line1 :: line2 :: rest -> (
      match parse_format ~prefix:format_prefix line1 with
      | Error _ as e -> e
      | Ok format -> (
          if not (String.starts_with ~prefix:roots_prefix line2) then
            Error
              (Printf.sprintf "the second line %s doesn't start with %S"
                 (quote_line line2) roots_prefix)
          else
            let text = drop_prefix ~prefix:roots_prefix line2 in
            let n = String.length roots_separator in
            let split i =
              let this_root = String.sub text 0 i in
              let roots_text =
                String.sub text (i + n) (String.length text - i - n)
              in
              (this_root, roots_text, archive_hash ~this_root ~roots:roots_text ~format)
            in
            match List.map split (occurrences roots_separator text) with
            | [] ->
                Error
                  (Printf.sprintf "the second line %s has no %S"
                     (quote_line line2) roots_separator)
            | first :: _ as splits ->
                let this_root, roots_text, computed_hash =
                  match List.find_opt (fun (_, _, h) -> h = hash) splits with
                  | Some split -> split
                  | None -> first
                in
                let written, features =
                  match rest with
                  | [] -> (None, [])
                  | line3 :: _ ->
                      let written, features = parse_written line3 in
                      (Some written, features)
                in
                Ok
                  {
                    format;
                    this_root;
                    roots_text;
                    roots = roots_around ~this_root roots_text;
                    written;
                    features;
                    computed_hash;
                    hash_matches = computed_hash = hash;
                  }))

(* Reading the directory *)

let max_line = 65536

(* The first [count] lines of [ic], without their newlines, and the
   number of the first line longer than [max_line] bytes, if any.  Reading
   stops at that line, having read only [max_line + 1] bytes of it, or at
   the end of the file.  A last line with no newline still counts. *)
let read_lines ic count =
  let buf = Buffer.create 256 in
  let rec line () =
    match In_channel.input_char ic with
    | None -> if Buffer.length buf = 0 then `Eof else `Line (Buffer.contents buf)
    | Some '\n' -> `Line (Buffer.contents buf)
    | Some c ->
        if Buffer.length buf >= max_line then `Too_long
        else (
          Buffer.add_char buf c;
          line ())
  in
  let rec lines number acc =
    if number > count then (List.rev acc, None)
    else (
      Buffer.clear buf;
      match line () with
      | `Eof -> (List.rev acc, None)
      | `Too_long -> (List.rev acc, Some number)
      | `Line l -> lines (number + 1) (l :: acc))
  in
  lines 1 []

let too_long_message n =
  Printf.sprintf "line %d is longer than %d bytes" n max_line

let fp_format_prefix = "Unison fingerprint cache format "

type contents =
  | Archive_header of header
  | Fingerprint_header of string
  | Lock_file
  | Unrecognised of string

type entry = {
  file : string;
  name : name;
  size : int64;
  mtime : float;
  contents : contents;
}

(* [with_lines path count f] is [f] applied to the result of [read_lines]
   on [path], or [Unrecognised] with the reason [path] couldn't be read. *)
let with_lines path count f =
  match Unix.openfile path [ Unix.O_RDONLY; Unix.O_CLOEXEC ] 0 with
  | exception Unix.Unix_error (e, _, _) -> Unrecognised (Unix.error_message e)
  | fd -> (
      let ic = Unix.in_channel_of_descr fd in
      set_binary_mode_in ic true;
      Fun.protect
        ~finally:(fun () -> close_in_noerr ic)
        (fun () ->
          match read_lines ic count with
          | lines, too_long -> f lines too_long
          | exception Sys_error msg -> Unrecognised msg))

let read_contents path name =
  match name.kind with
  | Lock -> Lock_file
  | Archive | New_archive | Scratch_archive ->
      with_lines path 3 (fun lines too_long ->
          match too_long with
          | Some n when n < 3 ->
              Unrecognised (too_long_message n)
          | Some _ | None -> (
              (* A third line too long to read is left out: it is only
                 informative, and lines 1 and 2 name the roots. *)
              match parse_header ~hash:name.hash lines with
              | Ok header -> Archive_header header
              | Error why -> Unrecognised why))
  | Fingerprint_cache ->
      with_lines path 1 (fun lines too_long ->
          match (lines, too_long) with
          | _, Some n -> Unrecognised (too_long_message n)
          | [], None -> Unrecognised "the file is empty"
          | line :: _, None -> (
            match parse_format ~prefix:fp_format_prefix line with
            | Ok format -> Fingerprint_header format
            | Error why -> Unrecognised why))

let read_entry dir file name =
  let path = Filename.concat dir file in
  let stat =
    try Ok (Unix.LargeFile.stat path)
    with Unix.Unix_error (e, _, _) -> (
      (* A dangling symbolic link: describe the link itself. *)
      try Ok (Unix.LargeFile.lstat path)
      with Unix.Unix_error _ -> Error (Unix.error_message e))
  in
  match stat with
  | Error why ->
      { file; name; size = 0L; mtime = 0.; contents = Unrecognised why }
  | Ok st ->
      let contents =
        match st.Unix.LargeFile.st_kind with
        | Unix.S_REG -> read_contents path name
        | Unix.S_DIR -> Unrecognised "it is a directory"
        | Unix.S_LNK -> Unrecognised "it is a symbolic link to nothing"
        | Unix.S_CHR | Unix.S_BLK | Unix.S_FIFO | Unix.S_SOCK ->
            Unrecognised "it is not a regular file"
      in
      {
        file;
        name;
        size = st.Unix.LargeFile.st_size;
        mtime = st.Unix.LargeFile.st_mtime;
        contents;
      }

let read_dir dir =
  let files = Sys.readdir dir in
  Array.sort compare files;
  Array.to_list files
  |> List.filter_map (fun file ->
         Option.map (fun name -> read_entry dir file name) (classify file))

(* Sets *)

type set = {
  set_hash : string;
  header : (entry * header) option;
  files : entry list;
}

let is_archive_kind = function
  | Archive | New_archive | Scratch_archive -> true
  | Lock | Fingerprint_cache -> false

let group entries =
  let by_hash = Hashtbl.create 64 in
  List.iter
    (fun e ->
      let h = e.name.hash in
      let others = Option.value (Hashtbl.find_opt by_hash h) ~default:[] in
      Hashtbl.replace by_hash h (e :: others))
    entries;
  let file_key e = (kind_order e.name.kind, e.file) in
  let make_set set_hash files =
    let files =
      List.sort (fun a b -> compare (file_key a) (file_key b)) files
    in
    (* The files are in the order ar, tm, sc, ..., so the first header
       found is the ar file's if it has one. *)
    let header =
      List.find_map
        (fun e ->
          match e.contents with
          | Archive_header h when is_archive_kind e.name.kind -> Some (e, h)
          | Archive_header _ | Fingerprint_header _ | Lock_file
          | Unrecognised _ ->
              None)
        files
    in
    { set_hash; header; files }
  in
  let sets =
    Hashtbl.fold (fun h files acc -> make_set h files :: acc) by_hash []
  in
  (* Sets with a host first, by host ignoring case; then sets whose root
     has no host; then sets with no header.  The hash makes the order
     total. *)
  let set_key s =
    match s.header with
    | Some (_, h) -> (
        match root_host h.this_root with
        | Some host ->
            (0, String.lowercase_ascii host, h.this_root, h.roots_text, s.set_hash)
        | None -> (1, "", h.this_root, h.roots_text, s.set_hash))
    | None -> (2, "", "", "", s.set_hash)
  in
  List.sort (fun a b -> compare (set_key a) (set_key b)) sets

(* Choosing sets by host *)

let host_matches ~pattern host =
  let pattern = String.lowercase_ascii pattern
  and host = String.lowercase_ascii host in
  pattern = host
  ||
  match String.index_opt host '.' with
  | Some i -> pattern = String.sub host 0 i
  | None -> false

let matching_hosts patterns set =
  match set.header with
  | None -> []
  | Some (_, h) ->
      List.filter_map root_host (h.this_root :: h.roots)
      |> List.filter (fun host ->
             List.exists (fun pattern -> host_matches ~pattern host) patterns)
      |> List.fold_left
           (fun seen host -> if List.mem host seen then seen else host :: seen)
           []
      |> List.rev
