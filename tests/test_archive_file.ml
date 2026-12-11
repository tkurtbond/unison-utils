(* test_archive_file: exercise Archive_file and Profile for
   tests/run-tests.

   test_archive_file describe DIR  describe DIR's files in the format of
                                   tests/fixtures.expected
   test_archive_file details DIR   everything read from DIR's state files
   test_archive_file cases DIR     plant odd files in the empty DIR, then
                                   print their details
   test_archive_file names         names, roots and headers from strings
   test_archive_file profiles DIR  the roots of DIR's profiles *)

open Archive_file

let printf = Printf.printf
let some_or none = function Some s -> s | None -> none

(* [q s] quotes [s] as [%S] does, but shows a string over 100 bytes as
   its first 40 and last 20 bytes and its length, so the expected output
   of the overlong-line cases stays readable. *)
let q s =
  let n = String.length s in
  if n <= 100 then Printf.sprintf "%S" s
  else
    Printf.sprintf "%S...%S (%d bytes)" (String.sub s 0 40)
      (String.sub s (n - 20) 20) n

(* describe: one line per file, as run-tests's describe_fixtures does. *)

let describe dir =
  let files = Sys.readdir dir in
  Array.sort compare files;
  Array.iter
    (fun file ->
      let path = Filename.concat dir file in
      let what =
        match classify file with
        | None -> if Sys.is_directory path then "directory" else "other"
        | Some name -> (
            let entry = read_entry dir file name in
            match (name.kind, entry.contents) with
            | _, Archive_header h ->
                Printf.sprintf "format %s, hash %s, %s" h.format
                  (if h.hash_matches then "ok" else "MISMATCH")
                  h.this_root
            | _, Fingerprint_header format ->
                "Unison fingerprint cache format " ^ format
            | _, Lock_file -> Printf.sprintf "lock, %Ld bytes" entry.size
            | (Archive | New_archive | Scratch_archive), Unrecognised _ ->
                "no archive header"
            | Fingerprint_cache, Unrecognised _ -> "not a fingerprint cache"
            | Lock, Unrecognised _ -> "unreadable lock")
      in
      printf "%s\t%s\n" file what)
    files

(* details *)

let print_root label root =
  printf "  %s %s: host %s, path %s\n" label (q root)
    (some_or "(none)" (root_host root))
    (q (root_path root))

let print_entry e =
  printf "%s\n" e.file;
  printf "  kind %s, hash %s%s, %Ld bytes\n" (prefix e.name.kind) e.name.hash
    (match e.name.pid with Some p -> ", pid " ^ p | None -> "")
    e.size;
  match e.contents with
  | Lock_file -> printf "  lock\n"
  | Fingerprint_header format -> printf "  fingerprint cache format %s\n" format
  | Unrecognised why -> printf "  unrecognised: %s\n" why
  | Archive_header h ->
      printf "  archive format %s, hash %s\n" h.format
        (if h.hash_matches then "matches"
         else "MISMATCH: the header gives " ^ h.computed_hash);
      print_root "this root" h.this_root;
      printf "  roots as written %s\n" (q h.roots_text);
      List.iter (print_root "root") h.roots;
      printf "  written %s\n"
        (match h.written with Some w -> q w | None -> "(no third line)");
      List.iter (fun f -> printf "  feature %s\n" (q f)) h.features

let details dir = List.iter print_entry (read_dir dir)

(* cases *)

let write path contents =
  Out_channel.with_open_bin path (fun oc -> output_string oc contents)

let md5 s = Digest.to_hex (Digest.string s)

let cases dir =
  let path file = Filename.concat dir file in
  let ar tag contents = write (path ("ar" ^ md5 tag)) contents in
  ar "empty" "";
  ar "no number" "Unison archive format x\nArchive for root //a//p synchronizing roots //a//p, //b//p\n";
  ar "not an archive" "#!/bin/sh\necho hello\n";
  ar "bad second line" "Unison archive format 23\nArchive of //a//p\n";
  ar "no separator" "Unison archive format 23\nArchive for root //a//p and //b//p\n";
  ar "long line"
    ("Unison archive format 23\nArchive for root //a//p synchronizing roots "
    ^ String.make (max_line + 10) 'x');
  (* Line 3 longer than max_line, with a newline after it. *)
  ar "long third line"
    ("Unison archive format 23\nArchive for root //a//p synchronizing roots //a//p, //b//p\n"
    ^ String.make (max_line + 1) 'w' ^ "\n");
  (* Exactly max_line bytes is allowed. *)
  let this_root = "//a//p" and roots = "//a//p, //b//" ^ String.make 100 'p' in
  let line2 = "Archive for root " ^ this_root ^ " synchronizing roots " ^ roots in
  let line3 = String.make max_line 'w' in
  write
    (path ("ar" ^ archive_hash ~this_root ~roots ~format:"23"))
    ("Unison archive format 23\n" ^ line2 ^ "\n" ^ line3 ^ "\n\000binary");
  (* Two lines only, ending without a newline. *)
  let this_root = "//b//p" and roots = "//a//p, //b//p" in
  write
    (path ("sc" ^ archive_hash ~this_root ~roots ~format:"23"))
    ("Unison archive format 23\nArchive for root " ^ this_root
   ^ " synchronizing roots " ^ roots);
  (* A format this program hasn't seen. *)
  let this_root = "//c//p" and roots = "//c//p, //d//p" in
  write
    (path ("ar" ^ archive_hash ~this_root ~roots ~format:"24"))
    ("Unison archive format 24\nArchive for root " ^ this_root
   ^ " synchronizing roots " ^ roots ^ "\nWritten at then - case insensitive mode\030\030F1\030\n\000");
  (* A file that can't be read.  (Root can read it anyway.) *)
  let unreadable = path ("ar" ^ md5 "unreadable") in
  write unreadable "Unison archive format 23\n";
  Unix.chmod unreadable 0;
  Unix.mkdir (path ("ar" ^ md5 "directory")) 0o755;
  Unix.symlink "nowhere" (path ("ar" ^ md5 "dangling"));
  Unix.mkfifo (path ("tm" ^ md5 "fifo")) 0o600;
  write (path ("fp" ^ md5 "empty fp")) "";
  write (path ("fp" ^ md5 "bad fp")) "Unison archive format 23\n";
  write (path ("fp" ^ md5 "no newline fp")) "Unison fingerprint cache format 3";
  write (path ("lk" ^ md5 "lock" ^ "4242")) "";
  details dir

(* names *)

let names () =
  let h = md5 "x" in
  printf "classify:\n";
  List.iter
    (fun file ->
      printf "  %-45s %s\n" file
        (match classify file with
        | None -> "not a state file"
        | Some n ->
            Printf.sprintf "%s %s%s" (prefix n.kind) n.hash
              (match n.pid with Some p -> " pid " ^ p | None -> "")))
    [
      "ar" ^ h; "tm" ^ h; "sc" ^ h; "fp" ^ h; "lk" ^ h; "lk" ^ h ^ "12345";
      "lk" ^ h ^ "12a"; "fp" ^ h ^ "1"; "ar" ^ h ^ ".bak"; "ar" ^ String.sub h 0 31;
      "ar" ^ String.uppercase_ascii h; "AR" ^ h; "xx" ^ h; "ar"; ""; "default.prf";
      "ar" ^ String.sub h 0 31 ^ "g";
    ];
  printf "split_roots:\n";
  List.iter
    (fun text ->
      printf "  %S ->%s\n" text
        (String.concat "" (List.map (Printf.sprintf " %S") (split_roots text))))
    [
      "//a//p, //b//p"; "//a//p/x, y, //b//p"; "//a//p, alias"; "alias, //b//p";
      "//a//p"; ""; "//a//p, //b//p, //c//p"; ", //b//p";
    ];
  printf "root_host and root_path:\n";
  List.iter
    (fun root ->
      printf "  %-28S host %-14s path %S\n" root
        (some_or "(none)" (root_host root))
        (root_path root))
    [
      "//central//home/u"; "//leaf3.example.org//home/u"; "//central/C:/Users";
      "/home/u"; "//host"; "///path"; "alias"; "//h/";
    ];
  printf "host_matches:\n";
  List.iter
    (fun (pattern, host) ->
      printf "  %-20S %-22S %b\n" pattern host (host_matches ~pattern host))
    [
      ("leaf1", "leaf1"); ("LEAF1", "leaf1"); ("leaf1", "Leaf1");
      ("leaf", "leaf1"); ("leaf1", "leaf"); ("leaf3", "leaf3.example.org");
      ("leaf3.example", "leaf3.example.org");
      ("leaf3.example.org", "leaf3.example.org");
      ("LEAF3.Example.ORG", "leaf3.example.org"); ("leaf3", "leaf3.");
      ("", "leaf1"); ("", ".hidden"); ("leaf3.example.org", "leaf3");
    ];
  printf "parse_header:\n";
  let show label hash lines =
    printf "  %s: " label;
    match parse_header ~hash lines with
    | Error why -> printf "error: %s\n" why
    | Ok hd ->
        printf "this root %S, roots %S, %s\n    split:%s\n" hd.this_root
          hd.roots_text
          (if hd.hash_matches then "hash matches" else "hash MISMATCH")
          (String.concat "" (List.map (Printf.sprintf " %S") hd.roots))
  in
  let line1 = "Unison archive format 23" in
  (* The separator inside this root: the second split is the right one. *)
  let this_root = "//a//p/x synchronizing roots y" and roots = "//a//p/x synchronizing roots y, //b//p" in
  let line2 = "Archive for root " ^ this_root ^ " synchronizing roots " ^ roots in
  show "separator in this root" (archive_hash ~this_root ~roots ~format:"23") [ line1; line2 ];
  show "separator in this root, wrong hash" h [ line1; line2 ];
  (* The separator inside the other root: the first split is right. *)
  let this_root = "//a//p" and roots = "//a//p, //b//p/x synchronizing roots y" in
  let line2 = "Archive for root " ^ this_root ^ " synchronizing roots " ^ roots in
  show "separator in the other root" (archive_hash ~this_root ~roots ~format:"23") [ line1; line2 ];
  (* The hash includes the format. *)
  let this_root = "//a//p" and roots = "//a//p, //b//p" in
  let line2 = "Archive for root " ^ this_root ^ " synchronizing roots " ^ roots in
  show "format 22 with format 22's hash" (archive_hash ~this_root ~roots ~format:"22")
    [ "Unison archive format 22"; line2 ];
  show "format 22 with format 23's hash" (archive_hash ~this_root ~roots ~format:"23")
    [ "Unison archive format 22"; line2 ];
  (* Splitting the roots beside this root. *)
  let header ~this_root ~roots =
    ( archive_hash ~this_root ~roots ~format:"23",
      [ line1; "Archive for root " ^ this_root ^ " synchronizing roots " ^ roots ] )
  in
  let both name ~this_root ~roots =
    let hash, lines = header ~this_root ~roots in
    show name hash lines
  in
  both "a root with no host second" ~this_root:"alias" ~roots:"//a//p, alias";
  both "a root with no host first" ~this_root:"//a//p" ~roots:"alias, //a//p";
  both "\", \" in this root, second" ~this_root:"//b//p/x, y" ~roots:"//a//p, //b//p/x, y";
  both "\", //\" in the other root" ~this_root:"//a//p" ~roots:"//a//p, //b//p/x, //y";
  both "one root" ~this_root:"//a//p" ~roots:"//a//p";
  both "this root at neither end" ~this_root:"//c//p" ~roots:"//a//p, //b//p";
  show "no lines" h [];
  show "trailing space in format" h [ line1 ^ " "; line2 ]

(* Profile: parsing roots and making candidates, from strings. *)

let profile_names () =
  printf "parse_root:\n";
  List.iter
    (fun text ->
      printf "  %-40S %s\n" text
        (match Profile.parse_root text with
        | None -> "None"
        | Some (Profile.Local p) -> Printf.sprintf "Local %S" p
        | Some (Profile.Remote { host; path }) ->
            Printf.sprintf "Remote %S %S" host path))
    [
      "/home/u"; "  /home/u  "; "src"; "file:////home/u"; "file:///home/u";
      "file://h/p"; "ssh://leaf1//home/u"; "ssh://leaf1/src";
      "ssh://u@leaf1//home/u"; "ssh://u.v@w@leaf1//home/u";
      "ssh://leaf1:2222//home/u"; "ssh://u@leaf1:2222/src"; "ssh://leaf1";
      "ssh://leaf1/"; "socket://leaf1:5000//home/u"; "ssh://[::1]//home/u";
      "socket://{/run/u.sock}//home/u"; "rsh://leaf1//home/u";
      "unison://leaf1//home/u"; "ssh:///home/u"; "ftp://leaf1//home/u";
      "SSH://leaf1//home/u"; "C:/Users/u";
    ];
  printf "candidates:\n";
  let show label ?(this_hosts = [ "central" ]) ?(known_roots = []) ?home
      roots =
    let cands =
      Profile.candidates ~this_hosts ~known_roots ~home
        { Profile.file = "p.prf"; roots }
    in
    printf "  %s: %d\n" label (List.length cands);
    List.iter
      (fun (c : Profile.candidate) ->
        printf "    %s  %S  %S  %s\n" c.format c.this_root c.roots_text
          (if c.hash
              = archive_hash ~this_root:c.this_root ~roots:c.roots_text
                  ~format:c.format
           then "hash ok"
           else "hash WRONG"))
      cands
  in
  show "local and remote" [ "/home/u"; "ssh://leaf1//home/u/" ];
  show "remote first, two hosts here" ~this_hosts:[ "central"; "Central" ]
    [ "ssh://leaf1//home/u"; "/home/u" ];
  show "two local roots" [ "/a"; "/b/" ];
  show "a short host and a known long one"
    ~known_roots:[ "//leaf3.example.org//x"; "//leaf30//x" ]
    [ "/home/u"; "ssh://leaf3//home/u" ];
  show "a long host and a known short one" ~known_roots:[ "//leaf3//x" ]
    [ "/home/u"; "ssh://leaf3.example.org//home/u" ];
  show "relative paths with a home and a known root" ~home:"/home/u"
    ~known_roots:[ "//leaf1//srv/u/src"; "//leaf1//srv/u/xsrc"; "//leaf2//srv/u/src" ]
    [ "src"; "ssh://leaf1/src" ];
  show "relative paths without a home" [ "src"; "ssh://leaf1/src" ];
  show "two remote roots" [ "ssh://a//p"; "ssh://b//p" ];
  show "one root" [ "/home/u" ];
  show "three roots" [ "/a"; "/b"; "/c" ];
  show "an unknown protocol" [ "/home/u"; "ftp://leaf1//home/u" ]

(* profiles: the roots of each profile in the directory. *)

let profiles dir =
  List.iter
    (fun (p : Profile.t) ->
      printf "%s:%s\n" p.file
        (String.concat "" (List.map (Printf.sprintf " %S") p.roots)))
    (Profile.read_dir dir)

let () =
  match Array.to_list Sys.argv |> List.tl with
  | [ "describe"; dir ] -> describe dir
  | [ "details"; dir ] -> details dir
  | [ "cases"; dir ] -> cases dir
  | [ "names" ] ->
      names ();
      profile_names ()
  | [ "profiles"; dir ] -> profiles dir
  | _ ->
      prerr_endline
        "usage: test_archive_file (describe DIR | details DIR | cases DIR | \
         names | profiles DIR)";
      exit 2
