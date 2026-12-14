import std/[os, strutils]

# По неубыванию: без повторов.
proc enumerate(remaining, minFactor: int; prefix: var seq[int];
               solutions: var seq[seq[int]]) =
  if prefix.len > 0 and remaining >= minFactor:
    solutions.add(prefix & @[remaining])

  var factor = minFactor
  while factor <= remaining div factor:
    if remaining mod factor == 0:
      prefix.add(factor)
      enumerate(remaining div factor, factor, prefix, solutions)
      # Отмена последнего выбора.
      prefix.setLen(prefix.len - 1)
    inc factor

proc main(): int =
  let args = commandLineParams()
  if args == @["--help"]:
    echo "Запуск: factorizations N"
    echo "N - целое число от 2 до 1000000. Ищем два и более множителя > 1."
    return 0
  if args.len != 1:
    stderr.writeLine("Ошибка: передайте одно целое число от 2 до 1000000.")
    return 2

  var number: int
  try:
    number = parseInt(args[0])
  except ValueError:
    stderr.writeLine("Ошибка: вход должен быть целым числом от 2 до 1000000.")
    return 2
  if number < 2 or number > 1_000_000:
    stderr.writeLine("Ошибка: число должно быть от 2 до 1000000.")
    return 2

  var prefix: seq[int] = @[]
  var solutions: seq[seq[int]] = @[]
  enumerate(number, 2, prefix, solutions)
  echo "Число: ", number
  for factors in solutions:
    var labels: seq[string] = @[]
    for factor in factors:
      labels.add($factor)
    echo number, " = ", labels.join(" * ")
  if solutions.len == 0:
    echo "Разложений на два и более множителя нет."
  echo "Количество разложений: ", solutions.len
  return 0

when isMainModule:
  quit(main())
