defmodule SkillPath.Profiles.GoalTemplates do
  @moduledoc """
  Ready-made goals with their target skills.

  Targets name skills rather than ids so the list stays readable; `targets/2`
  resolves names through the catalog and drops any it cannot find. Templates
  are the rule-based way to set a goal; the agent can instead read a goal
  written in free text.
  """
  alias SkillPath.Catalog
  alias SkillPath.Catalog.Skill

  @type template :: %{
          key: String.t(),
          kind: :role | :project | :stack,
          title: String.t(),
          description: String.t(),
          targets: [{String.t(), SkillPath.Profiles.Level.t()}]
        }

  @templates [
    %{
      key: "elixir_backend",
      kind: :stack,
      title: "Elixir backend developer",
      description: "Build and run web backends in Elixir with Phoenix and Ecto.",
      targets: [
        {"Elixir", :advanced},
        {"Phoenix", :advanced},
        {"OTP", :intermediate},
        {"Ecto", :intermediate},
        {"ExUnit", :intermediate},
        {"PostgreSQL", :advanced},
        {"REST API", :advanced},
        {"Docker", :intermediate},
        {"Git", :intermediate}
      ]
    },
    %{
      key: "liveview_fullstack",
      kind: :project,
      title: "Ship a Phoenix LiveView product",
      description: "Build a real-time web app end to end with LiveView.",
      targets: [
        {"Elixir", :intermediate},
        {"Phoenix", :intermediate},
        {"Phoenix LiveView", :advanced},
        {"Ecto", :intermediate},
        {"Tailwind", :intermediate},
        {"HTML", :intermediate},
        {"CSS", :intermediate}
      ]
    },
    %{
      key: "rust_systems",
      kind: :stack,
      title: "Rust developer",
      description: "Write safe, fast services and tools in Rust.",
      targets: [
        {"Rust", :advanced},
        {"Linux", :intermediate},
        {"Git", :intermediate},
        {"Docker", :intermediate},
        {"REST API", :intermediate}
      ]
    },
    %{
      key: "react_frontend",
      kind: :role,
      title: "React frontend developer",
      description: "Build production frontends with React and TypeScript.",
      targets: [
        {"React.js", :advanced},
        {"TypeScript", :advanced},
        {"Next.js", :intermediate},
        {"CSS", :advanced},
        {"Tailwind", :intermediate},
        {"Jest", :intermediate},
        {"Playwright", :beginner}
      ]
    },
    %{
      key: "devops",
      kind: :role,
      title: "DevOps engineer",
      description: "Automate delivery and run services in the cloud.",
      targets: [
        {"Docker", :advanced},
        {"Kubernetes", :advanced},
        {"Terraform", :intermediate},
        {"GitHub Actions", :advanced},
        {"AWS", :intermediate},
        {"Linux", :advanced},
        {"Bash", :advanced},
        {"Grafana", :beginner}
      ]
    },
    %{
      key: "ai_engineer",
      kind: :role,
      title: "AI engineer",
      description: "Build LLM features: prompting, retrieval and evaluation.",
      targets: [
        {"Python", :advanced},
        {"AI Engineering", :advanced},
        {"Prompt Engineering", :advanced},
        {"RAG", :intermediate},
        {"LangChain", :beginner},
        {"FastAPI", :intermediate}
      ]
    },
    %{
      key: "data_engineer",
      kind: :role,
      title: "Data engineer",
      description: "Build reliable data pipelines and warehouses.",
      targets: [
        {"Python", :advanced},
        {"SQL", :expert},
        {"Data Engineering", :advanced},
        {"Pandas", :intermediate},
        {"AWS", :intermediate},
        {"Docker", :intermediate}
      ]
    }
  ]

  @doc "All templates."
  @spec all() :: [template()]
  def all, do: @templates

  @doc "Finds a template by key."
  @spec fetch(String.t()) :: {:ok, template()} | :error
  def fetch(key) do
    case Enum.find(@templates, &(&1.key == key)) do
      nil -> :error
      template -> {:ok, template}
    end
  end

  @doc "Resolves a template's targets to `%{skill_id, level}` maps using the catalog."
  @spec targets(template(), [Skill.t()]) :: [%{skill_id: pos_integer(), level: atom()}]
  def targets(%{targets: targets}, skills) do
    for {name, level} <- targets, %Skill{id: id} <- [Catalog.match_name(skills, name)] do
      %{skill_id: id, level: level}
    end
  end
end
