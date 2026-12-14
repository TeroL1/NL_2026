open System
open System.IO
open System.Text
open System.Diagnostics
open System.Globalization
open System.Threading.Tasks

type Wave = { Rate: int; Samples: int16 array }

let require condition message = if not condition then failwith message

let readWave path =
    require (FileInfo(path).Length <= 50_000_000L) "WAV должен быть не больше 50 МБ"
    use stream = new MemoryStream(File.ReadAllBytes(path), false)
    use reader = new BinaryReader(stream, Encoding.ASCII, true)
    let tag () = Encoding.ASCII.GetString(reader.ReadBytes(4))
    require (stream.Length >= 12L && tag () = "RIFF") "Нужен файл RIFF/WAVE"
    let limit = int64 (reader.ReadUInt32()) + 8L
    require (limit = stream.Length && tag () = "WAVE") "Неверная длина или заголовок WAVE"
    let mutable rate = None
    let mutable samples = None
    while stream.Position < limit do
        require (stream.Position + 8L <= limit) "Обрезан заголовок WAV-чанка"
        let name = tag ()
        let size = int64 (reader.ReadUInt32())
        let next = stream.Position + size
        require (next <= limit) "Обрезано содержимое WAV-чанка"
        match name with
        | "fmt " ->
            require (rate.IsNone && size >= 16L) "Неверный или повторный fmt-чанк"
            let format = reader.ReadUInt16()
            let channels = reader.ReadUInt16()
            let sampleRate = reader.ReadUInt32()
            let byteRate = reader.ReadUInt32()
            let alignment = reader.ReadUInt16()
            let bits = reader.ReadUInt16()
            require (format = 1us && channels = 1us && bits = 16us) "Поддерживается только моно PCM 16 бит"
            require (sampleRate > 0u && sampleRate <= 192000u && alignment = 2us && byteRate = sampleRate * 2u) "Неверные параметры PCM"
            rate <- Some (int sampleRate)
        | "data" ->
            require (samples.IsNone && size % 2L = 0L) "Неверный или повторный data-чанк"
            samples <- Some (reader.ReadBytes(int size))
        | _ -> ()
        stream.Position <- next + size % 2L
        require (stream.Position <= limit) "Отсутствует байт выравнивания WAV-чанка"
    match rate, samples with
    | Some sampleRate, Some bytes ->
        use pcm = new BinaryReader(new MemoryStream(bytes))
        { Rate = sampleRate; Samples = Array.init (bytes.Length / 2) (fun _ -> pcm.ReadInt16()) }
    | _ -> failwith "В WAV нет fmt- или data-чанка"

let envelope attackMs releaseMs wave =
    let attack = int64 wave.Rate * int64 attackMs / 1000L
    let release = int64 wave.Rate * int64 releaseMs / 1000L
    let values = wave.Samples |> Array.mapi (fun index sample ->
        let rising = if attack = 0L then 1.0 else min 1.0 (float index / float attack)
        let falling = if release = 0L then 1.0 else min 1.0 (float (wave.Samples.Length - 1 - index) / float release)
        let gain = max 0.0 (min rising falling)
        int16 (Math.Round(float sample * gain, MidpointRounding.AwayFromZero)))
    { wave with Samples = values }

let writeWave path wave =
    use writer = new BinaryWriter(File.Create(path), Encoding.ASCII, false)
    let tag text = writer.Write(Encoding.ASCII.GetBytes(text: string))
    let size = uint32 (wave.Samples.Length * 2)
    tag "RIFF"
    writer.Write(36u + size)
    tag "WAVE"
    tag "fmt "
    writer.Write(16u)
    writer.Write(1us)
    writer.Write(1us)
    writer.Write(uint32 wave.Rate)
    writer.Write(uint32 wave.Rate * 2u)
    writer.Write(2us)
    writer.Write(16us)
    tag "data"
    writer.Write(size)
    for sample in wave.Samples do writer.Write(sample)

let number label minimum maximum (text: string) =
    match Int32.TryParse(text, NumberStyles.Integer, CultureInfo.InvariantCulture) with
    | true, value when value >= minimum && value <= maximum -> value
    | _ -> failwithf "%s: нужно целое число от %d до %d" label minimum maximum

let run (args: string array) =
    if args = [| "--help" |] then
        printfn "Запуск: dotnet fsi audio_envelope.fsx входная_папка выходная_папка attack_ms release_ms потоки"
    else
        require (args.Length = 5) "Нужны две папки, нарастание и затухание в мс, число потоков"
        let source = Path.GetFullPath(args[0])
        let destination = Path.GetFullPath(args[1])
        require (source <> destination) "Входная и выходная папки должны различаться"
        let attack = number "Нарастание" 0 60000 args[2]
        let release = number "Затухание" 0 60000 args[3]
        let workers = number "Потоки" 1 32 args[4]
        let files = Directory.GetFiles(source) |> Array.filter (fun path -> String.Equals(Path.GetExtension(path), ".wav", StringComparison.OrdinalIgnoreCase)) |> Array.sort
        require (files.Length > 0) "В папке нет WAV-файлов"
        let inputs = files |> Array.map (fun path ->
            try readWave path with error -> failwithf "%s: %s" (Path.GetFileName(path)) error.Message)
        let timer = Stopwatch.StartNew()
        let sequential = inputs |> Array.map (envelope attack release)
        timer.Stop()
        let sequentialMs = timer.Elapsed.TotalMilliseconds
        let results = Array.zeroCreate<Wave> inputs.Length
        let threadIds = Array.zeroCreate<int> inputs.Length
        let options = ParallelOptions(MaxDegreeOfParallelism = workers)
        timer.Restart()
        Parallel.For(0, inputs.Length, options, Action<int>(fun index ->
            results[index] <- envelope attack release inputs[index]
            threadIds[index] <- Environment.CurrentManagedThreadId)) |> ignore
        timer.Stop()
        require (Array.forall2 (fun a b -> a.Samples = b.Samples) sequential results) "Отсчёты двух расчётов различаются"
        Directory.CreateDirectory(destination) |> ignore
        printfn "Файлов: %d; предел параллелизма: %d; нарастание: %d мс; затухание: %d мс" files.Length workers attack release
        for index in 0 .. files.Length - 1 do
            let name = Path.GetFileNameWithoutExtension(files[index]) + "-envelope.wav"
            writeWave (Path.Combine(destination, name)) results[index]
            printfn "%s: %d Гц; %d отсчётов; поток %d" name results[index].Rate results[index].Samples.Length threadIds[index]
            if inputs[index].Samples.Length > 0 then
                let last = inputs[index].Samples.Length - 1
                let middle = inputs[index].Samples.Length / 2
                printfn "  первый: %d -> %d; середина: %d -> %d; последний: %d -> %d" inputs[index].Samples[0] results[index].Samples[0] inputs[index].Samples[middle] results[index].Samples[middle] inputs[index].Samples[last] results[index].Samples[last]
        printfn "Совпадение всех PCM-отсчётов с последовательным расчётом: да"
        printfn "Последовательно: %.3f мс; параллельно: %.3f мс" sequentialMs timer.Elapsed.TotalMilliseconds

try
    run fsi.CommandLineArgs[1..]
with error ->
    eprintfn "Ошибка: %s" error.Message
    exit 2
