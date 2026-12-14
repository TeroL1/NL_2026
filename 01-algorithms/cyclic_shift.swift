import Foundation

enum InputError: Error, CustomStringConvertible {
    case invalid(String)
    var description: String {
        switch self { case .invalid(let message): return message }
    }
}

func parseSequence(_ text: String) throws -> [Int64] {
    let tokens = text.split(whereSeparator: { $0.isWhitespace })
    guard tokens.count <= 100_000 else {
        throw InputError.invalid("В последовательности допускается до 100000 элементов.")
    }
    return try tokens.map { token in
        guard let value = Int64(token) else {
            throw InputError.invalid("Ожидалось целое 64-битное число: \(token)")
        }
        return value
    }
}

// Префикс-функция помогает продолжить поиск после несовпадения.
func prefixFunction(_ pattern: [Int64]) -> [Int] {
    var prefix = Array(repeating: 0, count: pattern.count)
    guard pattern.count > 1 else { return prefix }
    for index in 1..<pattern.count {
        var matched = prefix[index - 1]
        while matched > 0 && pattern[index] != pattern[matched] {
            matched = prefix[matched - 1]
        }
        if pattern[index] == pattern[matched] { matched += 1 }
        prefix[index] = matched
    }
    return prefix
}

// Ищем второй массив в первом, прочитанном два раза подряд.
func cyclicShift(_ source: [Int64], _ target: [Int64]) -> Int? {
    guard source.count == target.count else { return nil }
    let count = source.count
    if count == 0 { return 0 }
    let prefix = prefixFunction(target)
    var matched = 0
    for index in 0..<(2 * count - 1) {
        let value = source[index % count]
        while matched > 0 && value != target[matched] {
            matched = prefix[matched - 1]
        }
        if value == target[matched] { matched += 1 }
        // Начало первого полного совпадения даёт минимальный сдвиг.
        if matched == count { return index - count + 1 }
    }
    return nil
}

func main() throws {
    let args = Array(CommandLine.arguments.dropFirst())
    if args == ["--help"] {
        print("Запуск: cyclic_shift \"1 2 3 4\" \"3 4 1 2\"")
        print("Сдвиг влево: переносим начало первой последовательности в конец.")
        return
    }
    guard args.count == 2 else {
        throw InputError.invalid("Передайте две последовательности, каждую в кавычках.")
    }
    let source = try parseSequence(args[0])
    let target = try parseSequence(args[1])
    print("Первая последовательность: \(source)")
    print("Вторая последовательность: \(target)")
    if let shift = cyclicShift(source, target) {
        print("Циклический сдвиг влево: \(shift)")
    } else {
        print("Циклического сдвига нет.")
    }
}

do {
    try main()
} catch {
    FileHandle.standardError.write(Data("Ошибка: \(error)\n".utf8))
    exit(2)
}
