import java.io.{BufferedReader, InputStreamReader, OutputStreamWriter, BufferedWriter}
import java.net.{InetAddress, InetSocketAddress, ServerSocket, Socket}
import java.nio.charset.StandardCharsets.UTF_8
import scala.io.Source
import scala.util.Using

object TransferService {
  case class Departure(service: String, minute: Int)

  def time(text: String): Int = {
    require(text.matches("(?:[01][0-9]|2[0-3]):[0-5][0-9]"), "TIME_MUST_BE_HH_MM")
    text.take(2).toInt * 60 + text.drop(3).toInt
  }

  def clock(minute: Int): String = f"${minute / 60}%02d:${minute % 60}%02d"

  def loadSchedule(path: String): Vector[Departure] = {
    val lines = Using.resource(Source.fromFile(path, "UTF-8"))(_.getLines().toVector)
    require(lines.headOption.contains("service\tdeparture"), "INVALID_HEADER")
    val rows = lines.tail.filter(_.nonEmpty).map { line =>
      val fields = line.split("\t", -1)
      require(fields.length == 2 && fields(0).matches("[A-Za-z0-9_-]{1,32}"), "INVALID_DEPARTURE")
      Departure(fields(0), time(fields(1)))
    }
    require(rows.nonEmpty && rows.size <= 10000, "SCHEDULE_SIZE_MUST_BE_1_TO_10000")
    require(rows.map(_.service).distinct.size == rows.size, "DUPLICATE_SERVICE")
    rows.sortBy(row => (row.minute, row.service))
  }

  def answer(request: String, schedule: Vector[Departure]): String = {
    try {
      val fields = request.split("\t", -1)
      require(fields.length == 3 && fields(0) == "FIND", "USE_FIND_ARRIVAL_MINUTES")
      val arrival = time(fields(1))
      val minimum = fields(2).toIntOption.filter(n => n >= 0 && n <= 1440)
        .getOrElse(throw new IllegalArgumentException("MINUTES_MUST_BE_0_TO_1440"))
      val ready = arrival + minimum
      schedule.find(_.minute >= ready) match {
        case Some(row) => s"OK\t${row.service}\t${clock(row.minute)}\tWAIT=${row.minute - arrival}"
        case None => "OK\tNO_MATCH_TODAY"
      }
    } catch {
      case error: IllegalArgumentException => s"ERR\t${error.getMessage.stripPrefix("requirement failed: ")}"
    }
  }

  def readFrame(reader: BufferedReader): String = {
    val line = new StringBuilder
    var ch = reader.read()
    while (ch != 10) {
      require(ch != -1, "INCOMPLETE_REQUEST")
      require(line.length < 8192, "REQUEST_TOO_LONG")
      line.append(ch.toChar)
      ch = reader.read()
    }
    line.toString.stripSuffix("\r")
  }

  def serve(port: Int, path: String): Unit = {
    val schedule = loadSchedule(path)
    Using.resource(new ServerSocket()) { server =>
      server.setReuseAddress(true)
      server.bind(new InetSocketAddress(InetAddress.getByName("127.0.0.1"), port))
      println(s"READY 127.0.0.1:$port; departures=${schedule.size}; stop: Ctrl+C")
      while (true) {
        Using.resource(server.accept()) { socket =>
          socket.setSoTimeout(5000)
          try {
            val request = readFrame(new BufferedReader(new InputStreamReader(socket.getInputStream, UTF_8)))
            val response = answer(request, schedule)
            val writer = new BufferedWriter(new OutputStreamWriter(socket.getOutputStream, UTF_8))
            writer.write(response + "\n")
            writer.flush()
            println(s"$request -> $response")
          } catch {
            case error: Exception => System.err.println(s"Connection: ${error.getMessage}")
          }
        }
      }
    }
  }

  def call(port: Int, arrival: String, minimum: String): Unit = {
    require(!Seq(arrival, minimum).exists(_.exists(ch => "\t\r\n".contains(ch))), "ARGUMENT_CONTAINS_SEPARATOR")
    val request = s"FIND\t$arrival\t$minimum"
    require(request.length <= 8192, "REQUEST_TOO_LONG")
    Using.resource(new Socket()) { socket =>
      socket.connect(new InetSocketAddress("127.0.0.1", port), 5000)
      socket.setSoTimeout(5000)
      val writer = new BufferedWriter(new OutputStreamWriter(socket.getOutputStream, UTF_8))
      writer.write(request + "\n")
      writer.flush()
      val response = readFrame(new BufferedReader(new InputStreamReader(socket.getInputStream, UTF_8)))
      println(response)
      if (response.startsWith("ERR\t")) sys.exit(2)
    }
  }

  def main(args: Array[String]): Unit = {
    try {
      if (args.toSeq == Seq("--help")) {
        println("TransferService server PORT schedule.tsv")
        println("TransferService client PORT HH:MM minimum_minutes")
        return
      }
      require(args.length == 3 || args.length == 4, "USE_HELP")
      val port = args(1).toIntOption.filter(n => n >= 1024 && n <= 65535)
        .getOrElse(throw new IllegalArgumentException("INVALID_PORT"))
      args.toList match {
        case List("server", _, path) => serve(port, path)
        case List("client", _, arrival, minimum) => call(port, arrival, minimum)
        case _ => throw new IllegalArgumentException("USE_HELP")
      }
    } catch {
      case error: Exception =>
        System.err.println(s"Error: ${error.getMessage}")
        sys.exit(2)
    }
  }
}
