#import <Foundation/Foundation.h>
#include <errno.h>
#include <math.h>

@interface Measurement : NSObject
@property long long time;
@property(copy) NSString *value;
@end
@implementation Measurement
@end

static void fail(NSString *message) {
    @throw [NSException exceptionWithName:@"InputError" reason:message userInfo:nil];
}

static long long parseTime(NSString *text) {
    if (text.length == 0) fail(@"Пустая временная метка или допуск");
    for (NSUInteger i = 0; i < text.length; i++) {
        unichar c = [text characterAtIndex:i];
        if (c < '0' || c > '9') fail([@"Ожидалось целое число >= 0: " stringByAppendingString:text]);
    }
    errno = 0;
    char *end;
    long long value = strtoll(text.UTF8String, &end, 10);
    if (errno == ERANGE || *end != '\0') fail(@"Временная метка слишком велика");
    return value;
}

static NSArray<Measurement *> *readMeasurements(NSString *path) {
    NSError *error = nil;
    NSString *text = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:&error];
    if (!text) fail(error.localizedDescription);
    NSArray<NSString *> *lines = [text componentsSeparatedByString:@"\n"];
    NSMutableArray<Measurement *> *result = [NSMutableArray array];
    for (NSUInteger i = 0; i < lines.count; i++) {
        NSString *line = lines[i];
        if ([line hasSuffix:@"\r"]) line = [line substringToIndex:line.length - 1];
        if (i == 0) {
            if (![line isEqualToString:@"time_ms\tvalue"]) fail(@"Нужен заголовок time_ms<TAB>value");
            continue;
        }
        if (i == lines.count - 1 && line.length == 0) continue;
        NSArray<NSString *> *fields = [line componentsSeparatedByString:@"\t"];
        if (fields.count != 2) fail([NSString stringWithFormat:@"%@: строка %lu: нужны два поля", path, i + 1]);
        Measurement *item = [Measurement new];
        item.time = parseTime(fields[0]);
        const char *start = fields[1].UTF8String;
        char *end;
        errno = 0;
        double value = strtod(start, &end);
        if (end == start || *end != '\0' || errno == ERANGE || !isfinite(value)) {
            fail([NSString stringWithFormat:@"%@: строка %lu: неверное измерение", path, i + 1]);
        }
        item.value = fields[1];
        [result addObject:item];
    }
    return result;
}

static NSString *makeReport(NSArray<Measurement *> *first, NSArray<Measurement *> *second,
                            long long tolerance, NSUInteger *matchedCount) {
    NSMutableString *report = [NSMutableString stringWithString:@"status\ta_ms\ta_value\tb_ms\tb_value\tdelta_ms\n"];
    NSMutableIndexSet *used = [NSMutableIndexSet indexSet];
    *matchedCount = 0;
    for (Measurement *a in first) {
        Measurement *best = nil;
        NSUInteger bestIndex = NSNotFound;
        long long bestDistance = 0;
        for (NSUInteger i = 0; i < second.count; i++) {
            Measurement *b = second[i];
            long long distance = a.time >= b.time ? a.time - b.time : b.time - a.time;
            // При равном расстоянии выбираем более раннюю метку.
            if (!best || distance < bestDistance || (distance == bestDistance && b.time < best.time)) {
                best = b;
                bestIndex = i;
                bestDistance = distance;
            }
        }
        if (best && bestDistance <= tolerance) {
            [report appendFormat:@"MATCH\t%lld\t%@\t%lld\t%@\t%lld\n",
                a.time, a.value, best.time, best.value, bestDistance];
            [used addIndex:bestIndex];
            (*matchedCount)++;
        } else {
            [report appendFormat:@"A_ONLY\t%lld\t%@\t\t\t\n", a.time, a.value];
        }
    }
    for (NSUInteger i = 0; i < second.count; i++) {
        if (![used containsIndex:i]) {
            Measurement *b = second[i];
            [report appendFormat:@"B_ONLY\t\t\t%lld\t%@\t\n", b.time, b.value];
        }
    }
    return report;
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        @try {
            if (argc == 2 && strcmp(argv[1], "--help") == 0) {
                puts("Запуск: match_measurements первый.tsv второй.tsv допуск_мс отчёт.tsv");
                return 0;
            }
            if (argc != 5) fail(@"Нужны два входных файла, допуск в миллисекундах и файл отчёта");
            NSString *firstPath = [NSString stringWithUTF8String:argv[1]];
            NSString *secondPath = [NSString stringWithUTF8String:argv[2]];
            NSString *destination = [NSString stringWithUTF8String:argv[4]];
            NSString *target = [NSURL fileURLWithPath:destination].URLByResolvingSymlinksInPath.path;
            for (NSString *source in @[firstPath, secondPath]) {
                NSString *input = [NSURL fileURLWithPath:source].URLByResolvingSymlinksInPath.path;
                if ([input isEqualToString:target]) fail(@"Отчёт не должен совпадать с входным файлом");
            }
            long long tolerance = parseTime([NSString stringWithUTF8String:argv[3]]);
            NSArray<Measurement *> *first = readMeasurements(firstPath);
            NSArray<Measurement *> *second = readMeasurements(secondPath);
            NSUInteger matched;
            NSString *report = makeReport(first, second, tolerance, &matched);
            NSError *error = nil;
            if (![report writeToFile:destination atomically:YES encoding:NSUTF8StringEncoding error:&error]) {
                fail(error.localizedDescription);
            }
            printf("Записей A: %lu; B: %lu\nПар: %lu; без пары в A: %lu\nОтчёт: %s\n",
                (unsigned long)first.count, (unsigned long)second.count,
                (unsigned long)matched, (unsigned long)(first.count - matched), destination.UTF8String);
            return 0;
        } @catch (NSException *exception) {
            fprintf(stderr, "Ошибка: %s\n", exception.reason.UTF8String);
            return 2;
        }
    }
}
