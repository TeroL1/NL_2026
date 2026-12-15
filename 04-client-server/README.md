# Тема 4. Клиент-серверное взаимодействие

Четыре TCP-сервиса на Kotlin, Scala, Elixir и Perl. В каждом исходнике есть два режима: `server` и `client`. Сервер и клиент запускаются отдельными процессами в двух терминалах. Адрес — `127.0.0.1`, поэтому демонстрация целиком работает на одном компьютере.

Из корня репозитория перейдите в `04-client-server`. Нужны JDK, Kotlin, Scala CLI, Elixir с Erlang и Perl со стандартным `IO::Socket::INET`. На macOS зависимости можно установить через Homebrew:

```sh
brew install openjdk kotlin scala elixir
```

На Mac с Apple Silicon перед сборкой и запуском Kotlin и Scala выполните в каждом из двух терминалов:

```sh
export JAVA_HOME=/opt/homebrew/opt/openjdk/libexec/openjdk.jdk/Contents/Home
export PATH="$JAVA_HOME/bin:$PATH"
```

На другой системе укажите путь к своему JDK. Проверено на Kotlin 2.5.0, Scala 3.10.1 / Scala CLI 1.19.0, Elixir 1.20.5 / OTP 29 и Perl 5.34.1. Сторонних библиотек у программ нет. Первая сборка Scala может загрузить инструменты; перед записью её нужно выполнить заранее.

## 4.1. Kotlin: разностное кодирование

Первое число сохраняется, остальные заменяются разностями соседних элементов. При восстановлении разности последовательно прибавляются к предыдущему результату. Принимаются до 1000 знаковых 64-битных чисел, переполнение проверяется. Пустой список допустим.

Собрать один раз:

```sh
kotlinc delta_service.kt -include-runtime -d /tmp/nl2026_delta.jar
```

В терминале сервера:

```sh
java -jar /tmp/nl2026_delta.jar server 7401
```

После появления `READY` в терминале клиента:

```sh
java -jar /tmp/nl2026_delta.jar client 7401 ENCODE "10 13 12 20"
java -jar /tmp/nl2026_delta.jar client 7401 DECODE "10 3 -1 8"
java -jar /tmp/nl2026_delta.jar client 7401 ENCODE "1 wrong 2"
```

Первые ответы: `OK`, затем `10 3 -1 8` и `10 13 12 20`. В последнем случае — `ERR INVALID_INT64`; сервер продолжает работу. Это преобразование представления списка, оно не гарантирует уменьшения размера текстового сообщения.

## 4.2. Scala: подбор стыковки

Сервер при старте читает `schedule.tsv` с полями `service` и `departure`, проверяет записи и сортирует по времени, затем по имени рейса. Клиент передаёт прибытие в формате `HH:MM` и минимальное время пересадки от 0 до 1440 минут. Выбирается первое отправление не раньше прибытия плюс этот минимум. Рассматриваются только текущие сутки; перенос на завтра не выполняется.

Собрать один раз:

```sh
scala --power package --server=false --assembly transfer_service.scala -o /tmp/nl2026_transfer.jar --force
```

В терминале сервера:

```sh
java -jar /tmp/nl2026_transfer.jar server 7402 schedule.tsv
```

В терминале клиента:

```sh
java -jar /tmp/nl2026_transfer.jar client 7402 08:40 20
java -jar /tmp/nl2026_transfer.jar client 7402 09:00 35
java -jar /tmp/nl2026_transfer.jar client 7402 23:40 20
java -jar /tmp/nl2026_transfer.jar client 7402 25:00 20
```

Ответы: T2 в 09:00, ожидание 20 минут; T5 в 12:10, ожидание 190 минут; `NO_MATCH_TODAY`; ошибка формата времени. Ровно минимальное время пересадки допускается. `WAIT` — всё ожидание от прибытия до отправления. `schedule-invalid.tsv` содержит время 25:10 и отклоняется при старте сервера.

## 4.3. Elixir: контрольные точки

`route.txt` задаёт порядок `Start`, `Bridge`, `Finish`. У каждого участника свой счётчик пройденных точек. Принимается только следующая по порядку точка, повторы и пропуски отклоняются. Ошибка не меняет прогресс. Имена участников и точек содержат от 1 до 32 ASCII-букв, цифр, `_` или `-`.

В терминале сервера:

```sh
elixir checkpoint_service.exs server 7403 route.txt
```

В терминале клиента:

```sh
elixir checkpoint_service.exs client 7403 STATUS Ilya
elixir checkpoint_service.exs client 7403 PASS Ilya Start
elixir checkpoint_service.exs client 7403 PASS Ilya Start
elixir checkpoint_service.exs client 7403 PASS Ilya Finish
elixir checkpoint_service.exs client 7403 STATUS Ilya
elixir checkpoint_service.exs client 7403 PASS Ilya Bridge
elixir checkpoint_service.exs client 7403 PASS Ilya Finish
elixir checkpoint_service.exs client 7403 STATUS Anna
```

Прогресс Ilya меняется с `0/3` на `1/3`; повтор Start и преждевременный Finish отклоняются. После Bridge и Finish получается `3/3 NEXT=FINISHED`. У Anna остаётся `0/3`. Каждый запуск клиента создаёт новое соединение, состояние хранится на сервере в памяти. После перезапуска сервера оно сбрасывается. `route-invalid.txt` содержит повтор точки и отклоняется.

## 4.4. Perl: контраст цветов

Клиент передаёт цвет текста, фона и порог от 1 до 21. Цвет — шесть HEX-цифр с необязательным `#`. Сервер переводит компоненты sRGB в линейные значения, вычисляет относительные яркости и отношение `(Lmax + 0.05) / (Lmin + 0.05)`. С порогом сравнивается неокруглённое значение, в ответе выводятся шесть знаков после точки.

В терминале сервера:

```sh
perl contrast_service.pl server 7404
```

В терминале клиента:

```sh
perl contrast_service.pl client 7404 '#000000' '#FFFFFF' 4.5
perl contrast_service.pl client 7404 '#777777' '#FFFFFF' 4.5
perl contrast_service.pl client 7404 '#GG0000' '#FFFFFF' 4.5
```

Ответы: `21.000000 PASS`, `4.478089 FAIL`, ошибка `COLOR_MUST_BE_HEX6`. `FAIL` — корректный расчёт с недостаточным контрастом, а не ошибка программы. Проверяется только выбранный порог контраста пары цветов, не соответствие страницы всем требованиям доступности. Формулы: [WCAG 2.2, contrast ratio](https://www.w3.org/TR/WCAG22/#dfn-contrast-ratio) и [relative luminance](https://www.w3.org/TR/WCAG22/#dfn-relative-luminance).

## Обмен и остановка

Один запрос и один ответ на соединение; поля разделены TAB, сообщение заканчивается переводом строки. Kotlin: `ENCODE<TAB>числа` или `DECODE<TAB>числа`; Scala: `FIND<TAB>HH:MM<TAB>минуты`; Elixir: `PASS<TAB>участник<TAB>точка` или `STATUS<TAB>участник`; Perl: `CONTRAST<TAB>цвет<TAB>цвет<TAB>порог`. Клиенты сами формируют сообщения. Успех начинается с `OK`, ошибка данных — с `ERR`. Ошибки клиента завершают его с кодом 2; `NO_MATCH_TODAY` и `FAIL` — обычные результаты с кодом 0.

Запросы обрабатываются последовательно. Чтение соединения ограничено пятью секундами, предусмотрен предел длины сообщения. Неполное или слишком длинное сообщение может приводить к закрытию соединения. Закрытие клиента не останавливает сервер. Для остановки Kotlin, Scala и Perl нажмите Control+C в терминале сервера. Для Elixir нажмите Control+C, затем `a` в меню Erlang BREAK; при повторном Control+C среда также завершается. Все программы поддерживают `--help`.

JAR-файлы находятся в `/tmp` и не входят в репозиторий. После очистки `/tmp` их нужно собрать снова. Входные расписание и маршрут при работе не изменяются.
