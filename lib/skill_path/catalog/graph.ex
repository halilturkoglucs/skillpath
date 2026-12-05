defmodule SkillPath.Catalog.Graph do
  @moduledoc """
  The skill catalog's source data, read when the catalog is seeded.

  * the starter kit's skill graph from `skills.json` (any file of the same
    shape can replace it: a list of `{"id", "name", "parent_id"}`);
  * custom skills the graph lacks (Elixir and its ecosystem, Rust);
  * aliases used to match free text and CSV rows to skills;
  * the foundational skills, whose absence makes them a prerequisite.

  The file is checked row by row, so one bad row never stops the service:
  rows without a positive integer id or a name are skipped, a repeated id
  or name keeps its first row, a parent that does not exist or a parent
  loop makes the skill a root. Each fix comes back as a warning. A custom
  skill whose name the file already has is left out, and its children
  hang under the file's skill instead.
  """
  require Logger

  # Custom ids start well above the graph's largest id (1628) so they never clash.
  @custom [
    %{id: 100_001, name: "Elixir", parent_id: nil},
    %{id: 100_002, name: "Phoenix", parent_id: 100_001},
    %{id: 100_003, name: "OTP", parent_id: 100_001},
    %{id: 100_004, name: "Ecto", parent_id: 100_001},
    %{id: 100_005, name: "Phoenix LiveView", parent_id: 100_002},
    %{id: 100_006, name: "ExUnit", parent_id: 100_001},
    %{id: 100_007, name: "Rust", parent_id: nil}
  ]

  @aliases %{
    "JavaScript" => ["JS", "ECMAScript", "ES6"],
    "TypeScript" => ["TS"],
    "Node.js" => ["Node", "NodeJS"],
    "React.js" => ["React", "ReactJS"],
    "Vue.js" => ["Vue", "VueJS"],
    "Next.js" => ["NextJS"],
    "Nest.js" => ["NestJS"],
    "Express.js" => ["Express", "ExpressJS"],
    "Angular" => ["AngularJS"],
    "PostgreSQL" => ["Postgres", "psql"],
    "MongoDB" => ["Mongo"],
    "MSSQL" => ["SQL Server", "Microsoft SQL Server"],
    "Golang" => ["Go"],
    "C#" => ["CSharp", "C Sharp"],
    "C++" => ["CPP"],
    "Kubernetes" => ["k8s"],
    "AWS" => ["Amazon Web Services"],
    "Google Cloud" => ["GCP", "Google Cloud Platform"],
    "Azure" => ["Microsoft Azure"],
    "GitHub Actions" => ["GHA"],
    "Machine Learning" => ["ML"],
    "Tailwind" => ["Tailwind CSS", "TailwindCSS"],
    "Spring Boot" => ["Spring"],
    "REST API" => ["REST", "RESTful"],
    "Automation Testing" => ["Test Automation", "E2E Testing"],
    "Phoenix" => ["Phoenix Framework"],
    "OTP" => ["Erlang/OTP", "GenServer"],
    "Phoenix LiveView" => ["LiveView"]
  }

  @foundational MapSet.new([
                  "JavaScript",
                  "Python",
                  "Java",
                  "PHP",
                  "SQL",
                  ".NET",
                  "Golang",
                  "Dart",
                  "C++",
                  "HTML",
                  "CSS",
                  "API",
                  "Linux",
                  "Git",
                  "Elixir",
                  "Rust"
                ])

  @typedoc "A catalog entry before it is stored."
  @type entry :: %{
          id: pos_integer(),
          name: String.t(),
          parent_id: pos_integer() | nil,
          source: :graph | :custom,
          aliases: [String.t()],
          foundational: boolean()
        }

  @doc "The skill graph file: `skills.json` at the project root, or `SKILLS_JSON` when set (config/runtime.exs)."
  @spec path() :: Path.t()
  def path do
    Application.get_env(:skill_path, __MODULE__, [])[:path] || Path.expand("skills.json")
  end

  @doc "Every catalog entry from the graph file and the custom skills; warnings go to the log."
  @spec entries() :: [entry()]
  def entries do
    case load(path()) do
      {:ok, entries, warnings} ->
        Enum.each(warnings, &Logger.warning("skills.json: " <> &1))
        entries

      {:error, reason} ->
        raise ArgumentError, "cannot read the skill graph at #{path()}: #{reason}"
    end
  end

  @doc """
  Reads and checks a skill graph file, then adds the custom skills.

  Returns the entries and a warning for every row that was skipped or
  fixed, or an error when the file is missing or is not a JSON list.
  """
  @spec load(Path.t()) :: {:ok, [entry()], [String.t()]} | {:error, String.t()}
  def load(path) do
    with {:ok, text} <- read(path),
         {:ok, rows} <- decode(text) do
      {graph, warnings} = check(rows)
      {custom, custom_warnings} = custom_entries(graph)

      {:ok, Enum.map(graph, &decorate(&1, :graph)) ++ Enum.map(custom, &decorate(&1, :custom)),
       warnings ++ custom_warnings}
    end
  end

  # The path comes from config or the SKILLS_JSON variable set by whoever
  # runs the service, never from a request.
  # sobelow_skip ["Traversal.FileModule"]
  defp read(path) do
    case File.read(path) do
      {:ok, text} -> {:ok, text}
      {:error, reason} -> {:error, "the file could not be read (#{:file.format_error(reason)})"}
    end
  end

  defp decode(text) do
    case Jason.decode(text) do
      {:ok, rows} when is_list(rows) -> {:ok, rows}
      {:ok, _other} -> {:error, "the file is not a JSON list of skills"}
      {:error, _invalid} -> {:error, "the file is not valid JSON"}
    end
  end

  @doc false
  # Valid rows in file order, each fix as a warning. O(n) plus the loop check.
  @spec check([term()]) :: {[%{id: pos_integer(), name: String.t(), parent_id: pos_integer() | nil}], [String.t()]}
  def check(rows) do
    {kept, warnings, _ids, _names} =
      rows
      |> Enum.with_index(1)
      |> Enum.reduce({[], [], MapSet.new(), MapSet.new()}, &keep_row/2)

    {rooted, root_warnings} = kept |> Enum.reverse() |> fix_parents()
    {rooted, Enum.reverse(warnings, root_warnings)}
  end

  defp keep_row({row, n}, {kept, warnings, ids, names}) do
    with {:ok, %{id: id, name: name} = entry} <- parse_row(row),
         :ok <- unseen(ids, id, "id #{id}"),
         :ok <- unseen(names, String.downcase(name), "name #{inspect(name)}") do
      {[entry | kept], warnings, MapSet.put(ids, id), MapSet.put(names, String.downcase(name))}
    else
      {:error, reason} -> {kept, ["row #{n}: #{reason}; skipped" | warnings], ids, names}
    end
  end

  defp unseen(set, key, label),
    do: if(MapSet.member?(set, key), do: {:error, "#{label} repeats an earlier row"}, else: :ok)

  defp parse_row(%{"id" => id, "name" => name} = row) do
    with {:ok, id} <- positive_id(id),
         {:ok, name} <- name(name),
         {:ok, parent_id} <- parent(Map.get(row, "parent_id")) do
      {:ok, %{id: id, name: name, parent_id: parent_id}}
    end
  end

  defp parse_row(%{}), do: {:error, "no id or no name"}
  defp parse_row(_other), do: {:error, "not an object"}

  defp positive_id(id) when is_integer(id) and id > 0, do: {:ok, id}

  defp positive_id(id) when is_binary(id) do
    case Integer.parse(id) do
      {int, ""} when int > 0 -> {:ok, int}
      _invalid -> {:error, "id #{inspect(id)} is not a positive whole number"}
    end
  end

  defp positive_id(id), do: {:error, "id #{inspect(id)} is not a positive whole number"}

  defp name(name) when is_binary(name) do
    case String.trim(name) do
      "" -> {:error, "the name is empty"}
      trimmed -> {:ok, String.slice(trimmed, 0, 120)}
    end
  end

  defp name(_other), do: {:error, "the name is not text"}

  defp parent(nil), do: {:ok, nil}

  defp parent(id) do
    case positive_id(id) do
      {:ok, id} -> {:ok, id}
      {:error, _reason} -> {:error, "parent_id #{inspect(id)} is not a positive whole number"}
    end
  end

  # A missing parent, or a parent loop, makes the skill a root.
  defp fix_parents(rows) do
    ids = MapSet.new(rows, & &1.id)

    {rows, missing} =
      Enum.map_reduce(rows, [], fn row, missing ->
        if row.parent_id && not MapSet.member?(ids, row.parent_id),
          do: {%{row | parent_id: nil}, ["#{row.name}: parent #{row.parent_id} does not exist; made a root" | missing]},
          else: {row, missing}
      end)

    {rows, loops} = break_loops(rows)
    {rows, Enum.reverse(missing, loops)}
  end

  # Rows the walk from the roots never reaches sit in a parent loop. The
  # first of them in file order becomes a root, which frees the rest of its
  # loop; repeat until every row is reached.
  defp break_loops(rows, warnings \\ []) do
    reached = rows |> SkillPath.Catalog.parents_first() |> MapSet.new(& &1.id)

    case Enum.find(rows, &(not MapSet.member?(reached, &1.id))) do
      nil ->
        {rows, Enum.reverse(warnings)}

      %{id: id, name: name} ->
        rows = Enum.map(rows, &if(&1.id == id, do: %{&1 | parent_id: nil}, else: &1))
        break_loops(rows, ["#{name}: its parents loop back to it; made a root" | warnings])
    end
  end

  defp custom_entries(graph) do
    ids = MapSet.new(graph, & &1.id)
    by_name = Map.new(graph, &{String.downcase(&1.name), &1.id})

    {entries, warnings, _renamed} =
      Enum.reduce(@custom, {[], [], %{}}, fn custom, {entries, warnings, renamed} ->
        parent_id = Map.get(renamed, custom.parent_id, custom.parent_id)

        cond do
          Map.has_key?(by_name, String.downcase(custom.name)) ->
            {entries, warnings, Map.put(renamed, custom.id, by_name[String.downcase(custom.name)])}

          MapSet.member?(ids, custom.id) ->
            {entries, ["built-in skill #{custom.name} left out: the file uses its id #{custom.id}" | warnings], renamed}

          true ->
            {[%{custom | parent_id: parent_id} | entries], warnings, renamed}
        end
      end)

    {Enum.reverse(entries), Enum.reverse(warnings)}
  end

  defp decorate(%{name: name} = entry, source) do
    Map.merge(entry, %{
      source: source,
      aliases: Map.get(@aliases, name, []),
      foundational: MapSet.member?(@foundational, name)
    })
  end
end
