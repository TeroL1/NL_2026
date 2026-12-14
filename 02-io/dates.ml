let leap_year year =
  year mod 400 = 0 || (year mod 4 = 0 && year mod 100 <> 0)

let date_error line =
  let digit index = line.[index] >= '0' && line.[index] <= '9' in
  if String.length line < 10 then Some "нет даты YYYY-MM-DD"
  else if line.[4] <> '-' || line.[7] <> '-'
       || not (List.for_all digit [0; 1; 2; 3; 5; 6; 8; 9])
       || (String.length line > 10 && line.[10] <> ' ' && line.[10] <> '\t')
  then Some "неверный формат даты"
  else
    let year = int_of_string (String.sub line 0 4) in
    let month = int_of_string (String.sub line 5 2) in
    let day = int_of_string (String.sub line 8 2) in
    if year = 0 then Some "нулевой год"
    else if month < 1 || month > 12 then Some "месяц вне 1..12"
    else
      let days = [|31; (if leap_year year then 29 else 28); 31; 30;
                   31; 30; 31; 31; 30; 31; 30; 31|] in
      if day < 1 || day > days.(month - 1) then Some "такого дня нет"
      else None

let read_line_opt channel =
  try Some (input_line channel) with End_of_file -> None

let same_file first second =
  try
    let a = Unix.stat first and b = Unix.stat second in
    a.Unix.st_dev = b.Unix.st_dev && a.Unix.st_ino = b.Unix.st_ino
  with Unix.Unix_error (Unix.ENOENT, _, _) -> false

let check_journal source destination =
  if same_file source destination then
    invalid_arg "входной файл и отчёт должны различаться";
  let input = open_in source in
  Fun.protect ~finally:(fun () -> close_in_noerr input) (fun () ->
    let temporary, output = Filename.open_temp_file
      ~temp_dir:(Filename.dirname destination) ".dates-" ".tmp" in
    Fun.protect ~finally:(fun () ->
      close_out_noerr output;
      if Sys.file_exists temporary then Sys.remove temporary) (fun () ->
      let rec loop total invalid =
        match read_line_opt input with
        | None -> total, invalid
        | Some line ->
            let next_invalid =
              match date_error line with
              | None -> invalid
              | Some reason ->
                  Printf.fprintf output "%d\t%s\t%s\n" (total + 1) reason line;
                  invalid + 1
            in
            loop (total + 1) next_invalid
      in
      let total, invalid = loop 0 0 in
      close_out output;
      Unix.rename temporary destination;
      Printf.printf "Всего записей: %d\nНекорректных дат: %d\nОтчёт: %s\n"
        total invalid destination))

let () =
  try
    match Array.to_list Sys.argv with
    | [_; "--help"] ->
        print_endline "Запуск: ocaml -I +unix unix.cma dates.ml журнал.txt отчёт.txt"
    | [_; source; destination] -> check_journal source destination
    | _ -> invalid_arg "нужны входной файл журнала и путь к отчёту"
  with
  | Sys_error message | Invalid_argument message ->
      Printf.eprintf "Ошибка: %s\n" message; exit 2
  | Unix.Unix_error (error, operation, path) ->
      Printf.eprintf "Ошибка: %s: %s (%s)\n"
        operation (Unix.error_message error) path; exit 2
