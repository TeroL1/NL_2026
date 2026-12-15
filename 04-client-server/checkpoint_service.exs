defmodule CheckpointService do
  def port!(text) do
    case Integer.parse(text) do
      {port, ""} when port >= 1024 and port <= 65535 -> port
      _ -> raise ArgumentError, "INVALID_PORT"
    end
  end

  def load_route!(path) do
    route = File.read!(path) |> String.split(~r/\R/, trim: true) |> Enum.map(&String.trim/1)
    unless length(route) in 1..100 and Enum.all?(route, &Regex.match?(~r/\A[A-Za-z0-9_-]{1,32}\z/, &1)),
      do: raise(ArgumentError, "INVALID_ROUTE")
    unless length(Enum.uniq(route)) == length(route), do: raise(ArgumentError, "DUPLICATE_POINT")
    route
  end

  def status(person, count, route) do
    next = Enum.at(route, count, "FINISHED")
    "OK\t#{person}\t#{count}/#{length(route)}\tNEXT=#{next}"
  end

  def answer(request, route, progress) do
    try do
      fields = String.split(request, "\t")
      person = Enum.at(fields, 1, "")
      unless Regex.match?(~r/\A[A-Za-z0-9_-]{1,32}\z/, person),
        do: raise(ArgumentError, "INVALID_PARTICIPANT")
      count = Map.get(progress, person, 0)
      case fields do
        ["STATUS", ^person] -> {status(person, count, route), progress}
        ["PASS", ^person, point] ->
          index = Enum.find_index(route, &(&1 == point))
          cond do
            is_nil(index) -> {"ERR\tUNKNOWN_POINT", progress}
            index < count -> {"ERR\tALREADY_PASSED", progress}
            index > count -> {"ERR\tEXPECTED=#{Enum.at(route, count)}", progress}
            true ->
              {status(person, count + 1, route), Map.put(progress, person, count + 1)}
          end
        _ -> {"ERR\tUSE_PASS_PERSON_POINT_OR_STATUS_PERSON", progress}
      end
    rescue
      error in ArgumentError -> {"ERR\t#{Exception.message(error)}", progress}
    end
  end

  def accept_loop(listener, route, progress) do
    {:ok, socket} = :gen_tcp.accept(listener)
    {response, next_progress} =
      case :gen_tcp.recv(socket, 0, 5000) do
        {:ok, data} ->
          request = data |> String.trim_trailing("\n") |> String.trim_trailing("\r")
          answer(request, route, progress)
        {:error, reason} -> {"ERR\tNETWORK_#{reason}", progress}
      end
    :gen_tcp.send(socket, response <> "\n")
    :gen_tcp.close(socket)
    IO.puts(response)
    # Новое состояние передаётся следующему запросу только после проверки.
    accept_loop(listener, route, next_progress)
  end

  def serve(port, path) do
    route = load_route!(path)
    {:ok, listener} = :gen_tcp.listen(port, [:binary, packet: :line, packet_size: 8192,
      active: false, ip: {127, 0, 0, 1}, reuseaddr: true, send_timeout: 5000])
    IO.puts("READY 127.0.0.1:#{port}; route=#{Enum.join(route, " -> ")}; stop: Ctrl+C")
    try do
      accept_loop(listener, route, %{})
    after
      :gen_tcp.close(listener)
    end
  end

  def call(port, fields) do
    unless Enum.all?(fields, &(not String.contains?(&1, ["\t", "\r", "\n"]))),
      do: raise(ArgumentError, "ARGUMENT_CONTAINS_SEPARATOR")
    request = Enum.join(fields, "\t")
    unless byte_size(request) < 8192, do: raise(ArgumentError, "REQUEST_TOO_LONG")
    {:ok, socket} = :gen_tcp.connect({127, 0, 0, 1}, port,
      [:binary, packet: :line, packet_size: 8192, active: false], 5000)
    response = try do
      :ok = :gen_tcp.send(socket, request <> "\n")
      {:ok, data} = :gen_tcp.recv(socket, 0, 5000)
      String.trim_trailing(data, "\n")
    after
      :gen_tcp.close(socket)
    end
    IO.puts(response)
    if String.starts_with?(response, "ERR\t"), do: System.halt(2)
  end

  def main(args) do
    case args do
      ["--help"] ->
        IO.puts("checkpoint_service.exs server PORT route.txt")
        IO.puts("checkpoint_service.exs client PORT PASS person point")
        IO.puts("checkpoint_service.exs client PORT STATUS person")
      ["server", port, path] -> serve(port!(port), path)
      ["client", port, "PASS", person, point] -> call(port!(port), ["PASS", person, point])
      ["client", port, "STATUS", person] -> call(port!(port), ["STATUS", person])
      _ -> raise ArgumentError, "USE_HELP"
    end
  end
end

try do
  CheckpointService.main(System.argv())
rescue
  error ->
    IO.puts(:stderr, "Error: #{Exception.message(error)}")
    System.halt(2)
end
