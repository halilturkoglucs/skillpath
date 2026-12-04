defmodule SkillPath.Catalog.Skill do
  @moduledoc """
  A skill in the catalog.

  Skills come from two places: the starter kit's skill graph (`source: :graph`,
  ids as given in `skills.json`) and skills added on top of it (`source: :custom`),
  such as Elixir, which the graph does not contain. `parent_id` links a skill to
  its parent in the tree. `foundational` marks skills whose absence makes them a
  prerequisite for their children (a language, SQL, an API style); other parent
  links in the graph are grouping only, such as Jira under Project Management.
  """
  use Ecto.Schema

  import Ecto.Changeset

  @type t :: %__MODULE__{
          id: pos_integer() | nil,
          name: String.t() | nil,
          parent_id: pos_integer() | nil,
          source: :graph | :custom,
          aliases: [String.t()],
          foundational: boolean()
        }

  @max_name_length 60

  schema "skills" do
    field :name, :string
    field :source, Ecto.Enum, values: [:graph, :custom], default: :custom
    field :aliases, {:array, :string}, default: []
    field :foundational, :boolean, default: false

    belongs_to :parent, __MODULE__
    has_many :children, __MODULE__, foreign_key: :parent_id

    timestamps(type: :utc_datetime)
  end

  @doc """
  Changeset for a custom skill added by a user or proposed by the agent.

  The source is always `:custom` here; graph skills are only written by the seeder.
  """
  @spec custom_changeset(t(), map()) :: Ecto.Changeset.t()
  def custom_changeset(skill, attrs) do
    skill
    |> cast(attrs, [:name, :parent_id, :aliases])
    |> put_change(:source, :custom)
    |> update_change(:name, &normalize_name/1)
    |> update_change(:aliases, &normalize_aliases/1)
    |> validate_required([:name])
    |> validate_length(:name, min: 1, max: @max_name_length)
    |> validate_format(:name, ~r/^[\p{L}\p{N} .#+\/&()-]+$/u, message: "has unsupported characters")
    |> foreign_key_constraint(:parent_id)
    |> unique_constraint(:name, name: :skills_lower_name_index, message: "already exists")
  end

  defp normalize_name(name), do: name |> String.trim() |> String.replace(~r/\s+/, " ")

  defp normalize_aliases(aliases) do
    aliases
    |> Enum.map(&normalize_name/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.uniq_by(&String.downcase/1)
  end
end
