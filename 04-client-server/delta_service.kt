import java.io.BufferedReader
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.net.Socket
import kotlin.system.exitProcess

fun readFrame(reader: BufferedReader, limit: Int = 8192): String {
    val line = StringBuilder()
    while (true) {
        val ch = reader.read()
        require(ch != -1) { "INCOMPLETE_REQUEST" }
        if (ch == 10) return line.toString().removeSuffix("\r")
        require(line.length < limit) { "FRAME_TOO_LONG" }
        line.append(ch.toChar())
    }
}

fun transform(request: String): String {
    return try {
        val fields = request.split('\t')
        require(fields.size == 2) { "USE_ENCODE_OR_DECODE_AND_NUMBERS" }
        val operation = fields[0]
        require(operation == "ENCODE" || operation == "DECODE") { "UNKNOWN_COMMAND" }
        val text = fields[1].trim()
        val numbers = if (text.isEmpty()) emptyList() else text.split(Regex("\\s+")).map {
            it.toLongOrNull() ?: error("INVALID_INT64")
        }
        require(numbers.size <= 1000) { "TOO_MANY_NUMBERS" }
        val result = mutableListOf<Long>()
        for ((index, number) in numbers.withIndex()) {
            val value = when {
                index == 0 -> number
                operation == "ENCODE" -> Math.subtractExact(number, numbers[index - 1])
                else -> Math.addExact(result.last(), number)
            }
            result.add(value)
        }
        "OK\t" + result.joinToString(" ")
    } catch (_: ArithmeticException) {
        "ERR\tINT64_OVERFLOW"
    } catch (error: Exception) {
        "ERR\t${error.message}"
    }
}

fun serve(port: Int) {
    ServerSocket().use { server ->
        server.reuseAddress = true
        server.bind(InetSocketAddress(InetAddress.getByName("127.0.0.1"), port))
        println("READY 127.0.0.1:$port; stop: Ctrl+C")
        while (true) {
            server.accept().use { socket ->
                socket.soTimeout = 5000
                try {
                    val request = readFrame(socket.getInputStream().bufferedReader(Charsets.UTF_8))
                    val response = transform(request)
                    val writer = socket.getOutputStream().bufferedWriter(Charsets.UTF_8)
                    writer.write(response + "\n")
                    writer.flush()
                    println("$request -> $response")
                } catch (error: Exception) {
                    System.err.println("Connection: ${error.message}")
                }
            }
        }
    }
}

fun call(port: Int, operation: String, numbers: String) {
    require(listOf(operation, numbers).none { it.any { ch -> ch == '\n' || ch == '\r' || ch == '\t' } }) {
        "ARGUMENT_CONTAINS_SEPARATOR"
    }
    val request = "$operation\t$numbers"
    require(request.length <= 8192) { "REQUEST_TOO_LONG" }
    Socket().use { socket ->
        socket.connect(InetSocketAddress("127.0.0.1", port), 5000)
        socket.soTimeout = 5000
        val writer = socket.getOutputStream().bufferedWriter(Charsets.UTF_8)
        writer.write(request + "\n")
        writer.flush()
        val response = readFrame(socket.getInputStream().bufferedReader(Charsets.UTF_8), 32768)
        println(response)
        if (response.startsWith("ERR\t")) exitProcess(2)
    }
}

fun main(args: Array<String>) {
    try {
        if (args.contentEquals(arrayOf("--help"))) {
            println("delta_service server PORT")
            println("delta_service client PORT ENCODE|DECODE \"numbers separated by spaces\"")
            return
        }
        require(args.size == 2 || args.size == 4) { "USE_HELP" }
        val port = args[1].toIntOrNull() ?: error("INVALID_PORT")
        require(port in 1024..65535) { "PORT_MUST_BE_1024_TO_65535" }
        when {
            args.size == 2 && args[0] == "server" -> serve(port)
            args.size == 4 && args[0] == "client" -> call(port, args[2], args[3])
            else -> error("USE_HELP")
        }
    } catch (error: Exception) {
        System.err.println("Error: ${error.message}")
        exitProcess(2)
    }
}
