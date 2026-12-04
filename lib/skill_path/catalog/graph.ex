defmodule SkillPath.Catalog.Graph do
  @moduledoc """
  The skill catalog's source data, read at compile time.

  * the starter kit's skill graph from `skills.json`;
  * custom skills the graph lacks (Elixir and its ecosystem, Rust);
  * aliases used to match free text and CSV rows to skills;
  * the foundational skills, whose absence makes them a prerequisite.

  `skills.json` is an `@external_resource`, so editing it recompiles this module.
  """

  @graph_path Path.expand("../../../skills.json", __DIR__)
  @external_resource @graph_path

  @graph @graph_path
         |> File.read!()
         |> Jason.decode!()
         |> Enum.map(fn %{"id" => id, "name" => name, "parent_id" => parent_id} ->
           %{id: id, name: name, parent_id: parent_id}
         end)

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

  @doc "Every catalog entry: the kit's graph first, then the custom skills."
  @spec entries() :: [entry()]
  def entries do
    Enum.map(@graph, &decorate(&1, :graph)) ++ Enum.map(@custom, &decorate(&1, :custom))
  end

  defp decorate(%{name: name} = entry, source) do
    Map.merge(entry, %{
      source: source,
      aliases: Map.get(@aliases, name, []),
      foundational: MapSet.member?(@foundational, name)
    })
  end
end
