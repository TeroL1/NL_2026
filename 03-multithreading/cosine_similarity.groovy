import java.util.concurrent.Callable
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

class VectorPair {
    String name
    double[] left
    double[] right
}

class PairResult {
    Double similarity
    String worker
}

static double[] parseVector(String text) {
    if (text.trim().isEmpty()) throw new IllegalArgumentException('Пустой вектор')
    String[] tokens = text.trim().split(/\s+/)
    if (tokens.length > 100000) throw new IllegalArgumentException('В векторе допускается до 100000 чисел')
    tokens.collect { token ->
        double value = Double.parseDouble(token)
        if (!Double.isFinite(value)) throw new IllegalArgumentException('Числа должны быть конечными')
        value
    } as double[]
}

static List<VectorPair> readPairs(String path) {
    List<String> lines = new File(path).readLines('UTF-8')
    if (!lines || lines[0] != 'name\ta\tb') throw new IllegalArgumentException('Нужен заголовок name<TAB>a<TAB>b')
    List<VectorPair> pairs = []
    Set<String> names = new HashSet<>()
    lines.drop(1).eachWithIndex { line, offset ->
        if (!line.isEmpty()) {
            String[] fields = line.split('\t', -1)
            if (fields.length != 3 || fields[0].trim().isEmpty()) throw new IllegalArgumentException("Строка ${offset + 2}: нужны имя и два вектора")
            if (!names.add(fields[0])) throw new IllegalArgumentException("Повтор имени: ${fields[0]}")
            double[] a = parseVector(fields[1])
            double[] b = parseVector(fields[2])
            if (a.length != b.length) throw new IllegalArgumentException("${fields[0]}: размерности векторов различаются")
            pairs.add(new VectorPair(name: fields[0], left: a, right: b))
        }
    }
    if (pairs.isEmpty()) throw new IllegalArgumentException('Нет пар векторов')
    pairs
}

static PairResult calculate(VectorPair pair) {
    double scaleA = 0d, scaleB = 0d
    for (double value : pair.left) scaleA = Math.max(scaleA, Math.abs(value))
    for (double value : pair.right) scaleB = Math.max(scaleB, Math.abs(value))
    if (scaleA == 0d || scaleB == 0d) return new PairResult(similarity: null, worker: Thread.currentThread().name)
    double product = 0d, lengthA = 0d, lengthB = 0d
    for (int i = 0; i < pair.left.length; i++) {
        // Масштабирование сохраняет косинус и предотвращает переполнение.
        double a = pair.left[i] / scaleA
        double b = pair.right[i] / scaleB
        product += a * b
        lengthA += a * a
        lengthB += b * b
    }
    double cosine = product / (Math.sqrt(lengthA) * Math.sqrt(lengthB))
    new PairResult(similarity: Math.max(-1d, Math.min(1d, cosine)), worker: Thread.currentThread().name)
}

try {
    if (args.toList() == ['--help']) {
        println 'Запуск: groovy cosine_similarity.groovy vectors.tsv число_потоков'
        return
    }
    if (args.length != 2) throw new IllegalArgumentException('Нужны TSV-файл и число потоков от 1 до 32')
    int workers = Integer.parseInt(args[1])
    if (workers < 1 || workers > 32) throw new IllegalArgumentException('Число потоков должно быть от 1 до 32')
    List<VectorPair> pairs = readPairs(args[0])
    long started = System.nanoTime()
    List<PairResult> sequential = pairs.collect { calculate(it) }
    double sequentialMs = (System.nanoTime() - started) / 1e6d
    started = System.nanoTime()
    def pool = Executors.newFixedThreadPool(workers)
    List<PairResult> parallel
    try {
        def futures = pairs.collect { pair -> pool.submit({ -> calculate(pair) } as Callable<PairResult>) }
        parallel = futures.collect { it.get() }
    } finally {
        pool.shutdown()
        if (!pool.awaitTermination(30, TimeUnit.SECONDS)) pool.shutdownNow()
    }
    double parallelMs = (System.nanoTime() - started) / 1e6d
    if (!(0..<pairs.size()).every { sequential[it].similarity == parallel[it].similarity }) {
        throw new IllegalStateException('Результаты двух расчётов различаются')
    }
    println "Пар: ${pairs.size()}; потоков пула: ${workers}"
    pairs.eachWithIndex { pair, i ->
        Double value = parallel[i].similarity
        String text = value == null ? 'не определено: нулевой вектор' : String.format(Locale.ROOT, '%.6f', value)
        println "${pair.name}: ${text}; поток ${parallel[i].worker}"
    }
    println 'Совпадение с последовательным расчётом: да'
    println String.format(Locale.ROOT, 'Последовательно: %.3f мс; параллельно: %.3f мс', sequentialMs, parallelMs)
} catch (Exception error) {
    System.err.println('Ошибка: ' + (error.cause ?: error).message)
    System.exit(2)
}
