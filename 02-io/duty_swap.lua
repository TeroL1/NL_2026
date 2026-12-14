local function fail(message)
  error(message, 0)
end

local function day_number(date)
  local y, m, d = date:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
  if not y then fail("Неверная дата: " .. date) end
  y, m, d = tonumber(y), tonumber(m), tonumber(d)
  local leap = y % 400 == 0 or (y % 4 == 0 and y % 100 ~= 0)
  local months = {31, leap and 29 or 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31}
  if y < 1 or m < 1 or m > 12 or d < 1 or d > months[m] then
    fail("Такой даты нет: " .. date)
  end
  local previous = y - 1
  local number = 365 * previous + previous // 4 - previous // 100 + previous // 400 + d
  for month = 1, m - 1 do number = number + months[month] end
  return number
end

local function load_roster(path)
  local file, message = io.open(path, "r")
  if not file then fail(message) end
  local text, read_error = file:read("a")
  local closed, close_error = file:close()
  if not text then fail(read_error) end
  if not closed then fail(close_error) end
  local rows, history, seen = {}, {}, {}
  local line_number = 0
  for raw_line in (text .. "\n"):gmatch("(.-)\n") do
    line_number = line_number + 1
    local line = raw_line:gsub("\r$", "")
    if line_number == 1 then
      if line ~= "date\tperson" then fail("Нужен заголовок date<TAB>person") end
    elseif line:sub(1, 1) == "#" then
      history[#history + 1] = line
    elseif line ~= "" then
      local date, person = line:match("^([^\t]+)\t([^\t]+)$")
      if not date or not person:match("%S") then
        fail("Неверная запись в строке " .. line_number)
      end
      local day = day_number(date)
      if seen[day] then fail("Повтор даты: " .. date) end
      seen[day] = true
      rows[#rows + 1] = {date = date, day = day, person = person}
    end
  end
  table.sort(rows, function(a, b) return a.day < b.day end)
  return rows, history
end

local function longest_streak(rows, person)
  local longest, current, previous = 0, 0, nil
  for _, row in ipairs(rows) do
    if row.person == person then
      -- Сравниваем календарные дни, включая границы месяцев.
      current = previous and row.day == previous + 1 and current + 1 or 1
      longest = math.max(longest, current)
      previous = row.day
    end
  end
  return longest
end

local function save_roster(path, rows, history)
  local temporary = os.tmpname()
  local ok, message = pcall(function()
    local file, open_error = io.open(temporary, "w")
    if not file then fail(open_error) end
    local parts = {"date\tperson\n"}
    for _, row in ipairs(rows) do
      parts[#parts + 1] = row.date .. "\t" .. row.person .. "\n"
    end
    for _, entry in ipairs(history) do parts[#parts + 1] = entry .. "\n" end
    local written, write_error = file:write(table.concat(parts))
    local closed, close_error = file:close()
    if not written then fail(write_error) end
    if not closed then fail(close_error) end
    local renamed, rename_error = os.rename(temporary, path)
    if not renamed then fail(rename_error) end
  end)
  if not ok then os.remove(temporary); fail(message) end
end

local function main()
  if #arg == 1 and arg[1] == "--help" then
    print("Запуск: lua duty_swap.lua расписание.tsv дата1 дата2 лимит_подряд")
    return
  end
  if #arg ~= 4 then fail("Нужны файл, две даты и лимит дежурств подряд") end
  local path, first_date, second_date = arg[1], arg[2], arg[3]
  local limit = tonumber(arg[4])
  if not limit or math.type(limit) ~= "integer" or limit < 1 then
    fail("Лимит должен быть положительным целым числом")
  end
  day_number(first_date); day_number(second_date)
  if first_date == second_date then fail("Нужны разные даты") end
  local rows, history = load_roster(path)
  local first, second
  for _, row in ipairs(rows) do
    if row.date == first_date then first = row end
    if row.date == second_date then second = row end
  end
  if not first or not second then fail("Одна из дат отсутствует в расписании") end
  local a, b = first.person, second.person
  if a == b then fail("На обе даты назначен один участник: обмен ничего не меняет") end
  first.person, second.person = b, a
  local streak_a, streak_b = longest_streak(rows, a), longest_streak(rows, b)
  print(string.format("После обмена: %s — максимум %d подряд; %s — максимум %d подряд",
    a, streak_a, b, streak_b))
  if streak_a > limit or streak_b > limit then
    print("Обмен отклонён: превышен лимит " .. limit .. ". Файл не изменён.")
    return
  end
  history[#history + 1] = string.format("# SWAP %s %s:%s->%s %s:%s->%s limit=%d",
    os.date("!%Y-%m-%dT%H:%M:%SZ"), first_date, a, b, second_date, b, a, limit)
  save_roster(path, rows, history)
  print("Обмен сохранён. История — строки # SWAP в том же файле: " .. path)
end

local ok, message = pcall(main)
if not ok then
  io.stderr:write("Ошибка: " .. tostring(message) .. "\n")
  os.exit(2)
end
