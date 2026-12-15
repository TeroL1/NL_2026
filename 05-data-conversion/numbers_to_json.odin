package main

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:strconv"
import "core:strings"

fail :: proc(message: string) -> ! {
    fmt.eprintln("Error:", message)
    os.exit(2)
}

main :: proc() {
    if len(os.args) == 2 && os.args[1] == "--help" {
        fmt.println("numbers_to_json input.txt output.json")
        return
    }
    if len(os.args) != 3 { fail("USE_HELP") }
    input, output := os.args[1], os.args[2]
    input_path, input_err := filepath.abs(input)
    output_path, output_err := filepath.abs(output)
    defer delete(input_path)
    defer delete(output_path)
    if input_err != nil { fail("CANNOT_RESOLVE_INPUT") }
    if output_err == nil && input_path == output_path { fail("INPUT_AND_OUTPUT_MUST_DIFFER") }
    data, read_err := os.read_entire_file(input, context.allocator)
    if read_err != nil { fail("CANNOT_READ_INPUT") }
    defer delete(data)
    if len(data) > 8 * 1024 * 1024 { fail("INPUT_TOO_LARGE") }
    numbers := make([dynamic]i64, 0, 16)
    defer delete(numbers)
    lines := strings.split(string(data), "\n")
    defer delete(lines)
    for raw, index in lines {
        line := strings.trim_space(raw)
        if len(line) == 0 { continue }
        start := 0
        if line[0] == '+' || line[0] == '-' { start = 1 }
        valid := start < len(line)
        for ch in line[start:] {
            if ch < '0' || ch > '9' { valid = false }
        }
        value, parse_ok := strconv.parse_i64(line, 10)
        if !valid || !parse_ok {
            fmt.eprintf("Error at line %d: EXPECTED_DECIMAL_INT64\n", index + 1)
            os.exit(2)
        }
        append(&numbers, value)
    }
    encoded, encode_err := json.marshal(numbers[:])
    if encode_err != nil { fail("JSON_ENCODING_FAILED") }
    defer delete(encoded)
    if os.write_entire_file(output, encoded) != nil { fail("CANNOT_WRITE_OUTPUT") }
    fmt.printf("Numbers: %d\nSaved: %s\n", len(numbers), output)
}
