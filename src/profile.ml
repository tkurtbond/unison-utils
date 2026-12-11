(* Reading Unison's profiles for their roots.  See profile.mli. *)

type t = { file : string; roots : string list }

let starts_with ~prefix s = String.starts_with ~prefix s

(* Unison's [Util.trimWhitespace]: spaces, tabs, newlines and CRs. *)
let trim s =
  let is_space c = c = ' ' || c = '\t' || c = '\n' || c = '\r' in
  let n = String.length s in
  let i = ref 0 and j = ref n in
  while !i < n && is_space s.[!i] do incr i done;
  while !j > !i && is_space s.[!j - 1] do decr j done;
  String.sub s !i (!j - !i)

let read_lines path =
  match open_in_bin path with
  | exception Sys_error _ -> None
  | chan ->
      let rec loop acc =
        match input_line chan with
        | line -> loop (line :: acc)
        | exception End_of_file -> List.rev acc
      in
      let lines =
        Fun.protect ~finally:(fun () -> close_in_noerr chan) (fun () ->
            loop [])
      in
      Some lines

(* [prefs.ml], [profilePathname]. *)
let path_of dir ~add_ext name =
  let f = if Filename.is_relative name then Filename.concat dir name else name in
  if (not add_ext) || Sys.file_exists f then f else f ^ ".prf"

let remove_bom line =
  let bom = "\xef\xbb\xbf" in
  if starts_with ~prefix:bom line then
    String.sub line 3 (String.length line - 3)
  else line

let remove_trailing_cr line =
  let n = String.length line in
  if n > 0 && line.[n - 1] = '\r' then String.sub line 0 (n - 1) else line

(* [Util.splitIntoWords line ' ']: the words between runs of spaces. *)
let words line = List.filter (fun w -> w <> "") (String.split_on_char ' ' line)

let read dir file =
  (* [reading] holds the paths being read, to stop an include loop,
     which Unison itself doesn't guard against. *)
  let rec read_file reading path =
    if List.mem path reading then []
    else
      match read_lines path with
      | None -> []
      | Some lines ->
          let reading = path :: reading in
          let lines =
            match lines with
            | first :: rest -> remove_bom first :: rest
            | [] -> []
          in
          List.concat_map (fun line -> roots_of_line reading line) lines
  and roots_of_line reading line =
    let line = remove_trailing_cr line in
    let l = trim line in
    let included ~add_ext =
      match words line with
      | [ _; name ] -> read_file reading (path_of dir ~add_ext name)
      | _ -> []
    in
    if l = "" || l.[0] = '#' then []
    else if starts_with ~prefix:"include " line then included ~add_ext:true
    else if starts_with ~prefix:"source " line then included ~add_ext:false
    else if starts_with ~prefix:"include? " line then included ~add_ext:true
    else if starts_with ~prefix:"source? " line then included ~add_ext:false
    else
      match String.index_opt line '=' with
      | Some i when trim (String.sub line 0 i) = "root" ->
          [ trim (String.sub line (i + 1) (String.length line - i - 1)) ]
      | _ -> []
  in
  { file; roots = read_file [] (Filename.concat dir file) }

let read_dir dir =
  Sys.readdir dir |> Array.to_list
  |> List.filter (fun f ->
         Filename.check_suffix f ".prf"
         && match Sys.is_directory (Filename.concat dir f) with
            | is_dir -> not is_dir
            | exception Sys_error _ -> false)
  |> List.sort compare
  |> List.map (read dir)

(* Roots *)

type root = Local of string | Remote of { host : string; path : string }

(* The longest prefix of [s] from [i] whose characters satisfy [ok]. *)
let span ok s i =
  let n = String.length s in
  let j = ref i in
  while !j < n && ok s.[!j] do incr j done;
  !j

let is_alnum c =
  (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9')

(* [clroot.ml], [parseUri] and [parseRoot]. *)
let parse_root text =
  let s = trim text in
  let p = span (fun c -> (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')) s 0 in
  let after = String.sub s p (String.length s - p) in
  if p = 0 || not (starts_with ~prefix:"://" after) then Some (Local s)
  else
    let protocol = String.sub s 0 p in
    let rest = String.sub after 3 (String.length after - 3) in
    (* [user@]: the longest run of these characters ending in an [@]. *)
    let rest =
      let u =
        span (fun c -> is_alnum c || String.contains "-_.%@" c) rest 0
      in
      match String.rindex_from_opt rest (u - 1) '@' with
      | Some a when u > 0 -> String.sub rest (a + 1) (String.length rest - a - 1)
      | _ -> rest
    in
    let h, rest =
      if starts_with ~prefix:"[" rest then
        match String.index_opt rest ']' with
        | Some k ->
            ( String.sub rest 1 (k - 1),
              String.sub rest (k + 1) (String.length rest - k - 1) )
        | None -> ("", rest)
      else if starts_with ~prefix:"{" rest then
        match String.index_opt rest '}' with
        | Some k ->
            ( String.sub rest 0 (k + 1),
              String.sub rest (k + 1) (String.length rest - k - 1) )
        | None -> ("", rest)
      else
        let k = span (fun c -> is_alnum c || String.contains "-_%." c) rest 0 in
        (String.sub rest 0 k, String.sub rest k (String.length rest - k))
    in
    (* [:port] *)
    let rest =
      if starts_with ~prefix:":" rest then
        match String.index_opt rest '/' with
        | Some k -> String.sub rest k (String.length rest - k)
        | None -> ""
      else rest
    in
    (* The path is what follows the [/] after the host. *)
    let path =
      if starts_with ~prefix:"/" rest then
        String.sub rest 1 (String.length rest - 1)
      else rest
    in
    match protocol with
    | "file" ->
        (* As in [parseRoot], [file:///a] is the relative path [a]:
           [file:////a] is needed for [/a].  Checked with Unison 2.53.7 on
           2026-12-11. *)
        if h = "" then Some (Local path)
        else Some (Local ("//" ^ h ^ "/" ^ path))
    | "ssh" | "socket" | "rsh" | "unison" ->
        if h = "" then None else Some (Remote { host = h; path })
    | _ -> None

(* Candidate archives *)

type candidate = {
  profile : string;
  this_root : string;
  roots_text : string;
  format : string;
  hash : string;
}

let dedup l =
  let rec loop seen = function
    | [] -> List.rev seen
    | x :: rest -> loop (if List.mem x seen then seen else x :: seen) rest
  in
  loop [] l

let strip_slash p =
  let n = String.length p in
  if n > 1 && p.[n - 1] = '/' then String.sub p 0 (n - 1) else p

let from_home home rel =
  match home with
  | Some h when rel <> "" -> [ Filename.concat h rel ]
  | Some h -> [ h ]
  | None -> []

let short host =
  match String.index_opt host '.' with
  | Some i -> String.sub host 0 i
  | None -> host

let local_paths ~home path =
  let paths =
    if Filename.is_relative path then from_home home path else [ path ]
  in
  let real p = match Unix.realpath p with r -> [ r ] | exception _ -> [] in
  List.concat_map (fun p -> real p @ [ p ]) paths |> List.map strip_slash |> dedup

let remote_hosts ~known_hosts host =
  let written = [ host; short host ] in
  let known =
    List.filter
      (fun k ->
        List.exists
          (fun w -> Archive_file.host_matches ~pattern:w k)
          written)
      known_hosts
  in
  dedup (written @ known)

let remote_paths ~known_roots ~home ~hosts path =
  if starts_with ~prefix:"/" path then [ strip_slash path ]
  else
    let rel = strip_slash path in
    let known =
      if rel = "" then []
      else
        List.filter_map
          (fun r ->
            match Archive_file.root_host r with
            | Some h when List.mem h hosts ->
                let p = Archive_file.root_path r in
                if String.ends_with ~suffix:("/" ^ rel) p then Some p else None
            | _ -> None)
          known_roots
    in
    dedup (List.map strip_slash (from_home home rel) @ known)

(* [common.ml], [root2string]: a root is written [//host/path]. *)
let root_string host path = "//" ^ host ^ "/" ^ path

let candidates ~this_hosts ~known_roots ~home profile =
  match profile.roots with
  | [ r1; r2 ] -> (
      match (parse_root r1, parse_root r2) with
      | Some a, Some b ->
          let known_hosts =
            dedup (List.filter_map Archive_file.root_host known_roots)
          in
          let this_hosts = dedup this_hosts in
          (* Every way of writing a root, and whether it is local. *)
          let strings = function
            | Local path ->
                let paths = local_paths ~home path in
                ( true,
                  List.concat_map
                    (fun h -> List.map (root_string h) paths)
                    this_hosts )
            | Remote { host; path } ->
                let hosts = remote_hosts ~known_hosts host in
                let paths = remote_paths ~known_roots ~home ~hosts path in
                ( false,
                  List.concat_map
                    (fun h -> List.map (root_string h) paths)
                    hosts )
          in
          let local_a, sa = strings a and local_b, sb = strings b in
          let pairs =
            List.concat_map (fun x -> List.map (fun y -> (x, y)) sb) sa
          in
          let make this_root x y format =
            let roots_text = String.concat ", " (List.sort compare [ x; y ]) in
            let hash =
              Archive_file.archive_hash ~this_root ~roots:roots_text ~format
            in
            { profile = profile.file; this_root; roots_text; format; hash }
          in
          List.concat_map
            (fun (x, y) ->
              List.concat_map
                (fun format ->
                  (if local_a then [ make x x y format ] else [])
                  @ if local_b then [ make y x y format ] else [])
                [ "22"; "23" ])
            pairs
          |> List.fold_left
               (fun acc c ->
                 if List.exists (fun d -> d.hash = c.hash) acc then acc
                 else c :: acc)
               []
          |> List.rev
      | _ -> [])
  | _ -> []
