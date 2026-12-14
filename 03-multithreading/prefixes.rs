use std::{collections::HashSet, env, fs, thread, time::Instant};

struct Group {
    name: String,
    strings: Vec<String>,
}

struct Row {
    index: usize,
    prefix: String,
    worker: String,
}

fn common_prefix(strings: &[String]) -> String {
    let mut prefix = strings[0].clone();
    for text in &strings[1..] {
        prefix = prefix.chars().zip(text.chars())
            .take_while(|(a, b)| a == b).map(|(ch, _)| ch).collect();
        if prefix.is_empty() { break; }
    }
    prefix
}

fn read_groups(path: &str) -> Result<Vec<Group>, String> {
    let text = fs::read_to_string(path).map_err(|e| format!("{path}: {e}"))?;
    let mut groups = Vec::new();
    let mut names = HashSet::new();
    for (number, line) in text.lines().enumerate() {
        if line.is_empty() || line.starts_with('#') { continue; }
        let fields: Vec<&str> = line.split('\t').collect();
        if fields.len() < 2 || fields[0].trim().is_empty() {
            return Err(format!("Строка {}: нужны имя группы и хотя бы одна строка через TAB", number + 1));
        }
        let name = fields[0].trim().to_owned();
        if !names.insert(name.clone()) { return Err(format!("Повтор группы: {name}")); }
        groups.push(Group { name, strings: fields[1..].iter().map(|s| s.to_string()).collect() });
    }
    Ok(groups)
}

fn parallel_prefixes(groups: &[Group], workers: usize) -> Result<Vec<Row>, String> {
    if groups.is_empty() { return Ok(Vec::new()); }
    let batch_size = (groups.len() + workers - 1) / workers;
    thread::scope(|scope| {
        let mut handles = Vec::new();
        for (batch, chunk) in groups.chunks(batch_size).enumerate() {
            let handle = thread::Builder::new().name(format!("prefix-{}", batch + 1))
                .spawn_scoped(scope, move || {
                    let worker = thread::current().name().unwrap_or("worker").to_owned();
                    chunk.iter().enumerate().map(|(offset, group)| Row {
                        index: batch * batch_size + offset,
                        prefix: common_prefix(&group.strings),
                        worker: worker.clone(),
                    }).collect::<Vec<_>>()
                }).map_err(|e| format!("Не удалось создать поток: {e}"))?;
            handles.push(handle);
        }
        let mut rows = Vec::new();
        for handle in handles {
            rows.extend(handle.join().map_err(|_| "Ошибка рабочего потока".to_owned())?);
        }
        rows.sort_by_key(|row| row.index);
        Ok(rows)
    })
}

fn run() -> Result<(), String> {
    let args: Vec<String> = env::args().skip(1).collect();
    if args == ["--help"] {
        println!("Запуск: prefixes groups.tsv число_потоков");
        println!("Строка файла: группа<TAB>строка1<TAB>строка2... Пустые строки-поля допустимы.");
        return Ok(());
    }
    if args.len() != 2 { return Err("Нужны файл групп и число потоков от 1 до 32".into()); }
    let requested = args[1].parse::<usize>().map_err(|_| "Число потоков должно быть целым")?;
    if !(1..=32).contains(&requested) { return Err("Число потоков должно быть от 1 до 32".into()); }
    let groups = read_groups(&args[0])?;
    let workers = requested.min(groups.len());
    let started = Instant::now();
    let sequential: Vec<String> = groups.iter().map(|g| common_prefix(&g.strings)).collect();
    let sequential_time = started.elapsed();
    let started = Instant::now();
    let parallel = parallel_prefixes(&groups, workers)?;
    let parallel_time = started.elapsed();
    if parallel.iter().any(|row| row.prefix != sequential[row.index]) {
        return Err("Параллельный результат не совпал с последовательным".into());
    }
    println!("Групп: {}; запрошено потоков: {requested}", groups.len());
    for row in &parallel {
        println!("{}: {:?}; поток {}", groups[row.index].name, row.prefix, row.worker);
    }
    println!("Совпадение с последовательным расчётом: да");
    println!("Последовательно: {:.3} мс; параллельно: {:.3} мс",
        sequential_time.as_secs_f64() * 1000.0, parallel_time.as_secs_f64() * 1000.0);
    Ok(())
}

fn main() {
    if let Err(message) = run() {
        eprintln!("Ошибка: {message}");
        std::process::exit(2);
    }
}
