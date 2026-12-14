import std.algorithm : max;
import std.array : split;
import std.ascii : isAlphaNum;
import std.conv : to;
import std.exception : enforce;
import std.file : readText, write, mkdirRecurse;
import std.format : format;
import std.math : tan, PI, isFinite;
import std.parallelism : TaskPool;
import std.path : buildPath;
import std.stdio : writeln, writefln, stderr;
import std.string : splitLines;

struct Light {
    string name;
    bool fromLeft;
    double angle;
}

bool[] shadowMap(const(double)[] heights, Light light) {
    auto result = new bool[heights.length];
    double beam = -double.infinity;
    double slope = tan(light.angle * PI / 180.0);
    foreach (step; 0 .. heights.length) {
        size_t index = light.fromLeft ? step : heights.length - 1 - step;
        if (step > 0) beam -= slope;
        result[index] = beam > heights[index] + 1e-9;
        beam = max(beam, heights[index]);
    }
    return result;
}

double[] readHeights(string path) {
    double[] heights;
    foreach (token; readText(path).split()) {
        double height = token.to!double;
        enforce(isFinite(height) && height >= 0 && height <= 1_000_000,
            "Высоты должны быть конечными числами от 0 до 1000000");
        heights ~= height;
    }
    enforce(heights.length > 0 && heights.length <= 100_000, "Нужно от 1 до 100000 высот");
    return heights;
}

Light[] readLights(string path) {
    auto lines = readText(path).splitLines();
    enforce(lines.length > 0 && lines[0] == "name\tside\tangle_deg", "Нужен заголовок name<TAB>side<TAB>angle_deg");
    Light[] lights;
    bool[string] names;
    foreach (number, line; lines[1 .. $]) {
        if (line.length == 0) continue;
        auto fields = line.split('\t');
        enforce(fields.length == 3, format("Строка %s: нужны три поля", number + 2));
        enforce(fields[0].length > 0, "Пустое имя направления");
        foreach (c; fields[0]) enforce(isAlphaNum(c) || c == '-' || c == '_', "В имени допустимы ASCII-буквы, цифры, - и _");
        enforce((fields[0] in names) is null, "Повтор имени направления");
        names[fields[0]] = true;
        enforce(fields[1] == "left" || fields[1] == "right", "Сторона должна быть left или right");
        double angle = fields[2].to!double;
        enforce(isFinite(angle) && angle > 0 && angle < 90, "Угол должен быть больше 0 и меньше 90 градусов");
        lights ~= Light(fields[0], fields[1] == "left", angle);
    }
    enforce(lights.length > 0, "Нет направлений света");
    return lights;
}

int main(string[] args) {
    try {
        if (args.length == 2 && args[1] == "--help") {
            writeln("Запуск: shadows heights.txt lights.tsv папка_отчётов число_потоков");
            return 0;
        }
        enforce(args.length == 5, "Нужны файл высот, направления света, папка отчётов и число потоков");
        int workers = args[4].to!int;
        enforce(workers >= 1 && workers <= 32, "Число потоков должно быть от 1 до 32");
        auto heights = readHeights(args[1]);
        auto lights = readLights(args[2]);
        auto sequential = new bool[][](lights.length);
        foreach (i, light; lights) sequential[i] = shadowMap(heights, light);
        auto parallel = new bool[][](lights.length);
        auto pool = new TaskPool(workers);
        scope(exit) pool.finish(true);
        // Каждый проход записывает только свою карту.
        foreach (i, light; pool.parallel(lights, 1)) {
            parallel[i] = shadowMap(heights, light);
        }
        enforce(parallel == sequential, "Результаты двух расчётов не совпали");
        mkdirRecurse(args[3]);
        writefln("Точек: %s; направлений: %s; рабочих потоков пула: %s", heights.length, lights.length, workers);
        foreach (i, light; lights) {
            string bits;
            size_t shaded;
            string csv = "index,height,shadow\n";
            foreach (index, shadow; parallel[i]) {
                bits ~= shadow ? '1' : '0';
                shaded += shadow ? 1 : 0;
                csv ~= format("%s,%.6f,%s\n", index, heights[index], shadow ? 1 : 0);
            }
            auto path = buildPath(args[3], light.name ~ ".csv");
            write(path, csv);
            writefln("%s: %s; в тени %s; %s", light.name, bits, shaded, path);
        }
        writeln("Совпадение с последовательным расчётом: да");
        writeln("В маске 1 означает тень, 0 — освещённую точку. Основной поток также может участвовать в расчёте.");
        return 0;
    } catch (Exception error) {
        stderr.writeln("Ошибка: ", error.msg);
        return 2;
    }
}
