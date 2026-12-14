function read_graph(path::String)
    isfile(path) || throw(ArgumentError("Файл не найден: $path"))
    records = Tuple{Int, Vector{String}}[]
    for (line_number, raw) in enumerate(readlines(path))
        line = strip(first(split(raw, '#'; limit=2)))
        isempty(line) && continue
        push!(records, (line_number, String.(split(line))))
    end
    isempty(records) && throw(ArgumentError("Файл графа пуст."))
    length(records[1][2]) == 2 || throw(ArgumentError("Первая строка должна содержать N M."))
    header = tryparse.(Int, records[1][2])
    any(isnothing, header) && throw(ArgumentError("N и M должны быть целыми числами."))
    n, m = header
    1 <= n <= 100_000 || throw(ArgumentError("N должно быть от 1 до 100000."))
    0 <= m <= 500_000 || throw(ArgumentError("M должно быть от 0 до 500000."))
    length(records) - 1 == m || throw(ArgumentError("Число рёбер не совпадает с M=$m."))

    graph = [Int[] for _ in 1:n]
    for (line_number, words) in records[2:end]
        length(words) == 2 || throw(ArgumentError("Строка $line_number: ожидаются две вершины."))
        edge = tryparse.(Int, words)
        any(isnothing, edge) && throw(ArgumentError("Строка $line_number: вершины должны быть целыми."))
        u, v = edge
        (1 <= u <= n && 1 <= v <= n) ||
            throw(ArgumentError("Строка $line_number: вершины должны быть от 1 до $n."))
        push!(graph[u], v)
        push!(graph[v], u)
    end
    return graph, m
end

function shortest_path(graph, start::Int, target::Int; trace=false)
    # BFS обходит вершины по слоям.
    distance = fill(-1, length(graph))
    parent = fill(0, length(graph))
    queue = [start]
    head = 1
    distance[start] = 0

    while head <= length(queue)
        vertex = queue[head]
        head += 1
        trace && println("Обрабатываем вершину $vertex; расстояние $(distance[vertex])")
        vertex == target && break
        for neighbor in graph[vertex]
            if distance[neighbor] == -1
                distance[neighbor] = distance[vertex] + 1
                parent[neighbor] = vertex
                push!(queue, neighbor)
                trace && println("  Добавили $neighbor в очередь; предок $vertex")
            end
        end
    end

    distance[target] == -1 && return nothing
    # Восстановление пути по предкам.
    path = Int[]
    vertex = target
    while vertex != 0
        push!(path, vertex)
        vertex = parent[vertex]
    end
    reverse!(path)
    return path
end

function main(args)
    args == ["--help"] && begin
        println("Запуск: julia shortest_path.jl [--trace] graph.txt START TARGET")
        return 0
    end
    trace = "--trace" in args
    args = filter(arg -> arg != "--trace", args)
    length(args) == 3 || throw(ArgumentError("Передайте файл графа, начальную и конечную вершины."))
    graph, m = read_graph(args[1])
    start, target = tryparse(Int, args[2]), tryparse(Int, args[3])
    (isnothing(start) || isnothing(target)) &&
        throw(ArgumentError("Начальная и конечная вершины должны быть целыми."))
    n = length(graph)
    (1 <= start <= n && 1 <= target <= n) ||
        throw(ArgumentError("Начальная и конечная вершины должны быть от 1 до $n."))
    println("Граф: $n вершин, $m рёбер; неориентированный")
    println("Начало: $start; цель: $target")
    path = shortest_path(graph, start, target; trace=trace)
    if isnothing(path)
        println("Путь не найден.")
    else
        println("Кратчайший путь: ", join(path, " -> "))
        println("Длина пути в рёбрах: ", length(path) - 1)
    end
    return 0
end

if abspath(PROGRAM_FILE) == @__FILE__
    try
        exit(main(ARGS))
    catch error
        if error isa ArgumentError || error isa SystemError
            println(stderr, "Ошибка: ", sprint(showerror, error))
            exit(2)
        end
        rethrow()
    end
end
