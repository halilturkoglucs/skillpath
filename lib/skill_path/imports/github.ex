defmodule SkillPath.Imports.GitHub do
  @moduledoc """
  Reads a learner's public GitHub repositories and turns their languages
  and topics into skill claims.

  The only network call is a GET to `api.github.com/users/<name>/repos`,
  made when the learner gives a user name. The name is checked against
  GitHub's rules before the URL is built, so input can never change the
  host or path. No token is used (public data only, 60 requests an hour
  per IP), redirects are not followed, and nothing from the response is
  stored except the claims the learner keeps.
  """
  alias SkillPath.Catalog
  alias SkillPath.Profiles.Level

  @api "https://api.github.com"
  # GitHub user names: letters, digits and single hyphens, up to 39 characters.
  @name ~r/\A[A-Za-z0-9](?:[A-Za-z0-9]|-(?=[A-Za-z0-9])){0,38}\z/
  @link ~r{\A(?:https?://)?(?:www\.)?github\.com/([^/?#]+)/?(?:[?#].*)?\z}i

  @type claim :: %{
          skill_id: pos_integer(),
          name: String.t(),
          level: Level.t(),
          evidence: String.t(),
          source: :github
        }

  @doc "The user name in a name or a github.com profile link."
  @spec username(String.t()) :: {:ok, String.t()} | {:error, String.t()}
  def username(input) when is_binary(input) do
    input = String.trim(input)

    candidate =
      case Regex.run(@link, input) do
        [_, name] -> name
        nil -> input
      end

    if Regex.match?(@name, candidate),
      do: {:ok, candidate},
      else: {:error, "That doesn't look like a GitHub user name or profile link."}
  end

  @doc "The user's public repositories, most recently pushed first."
  @spec fetch(String.t()) :: {:ok, [map()]} | {:error, String.t()}
  def fetch(name) do
    with {:ok, name} <- username(name) do
      [
        base_url: @api,
        url: "/users/#{name}/repos",
        params: [per_page: 100, sort: "pushed", type: "owner"],
        headers: [{"accept", "application/vnd.github+json"}, {"user-agent", "SkillPath"}],
        receive_timeout: 8_000,
        connect_options: [timeout: 5_000],
        redirect: false,
        retry: false
      ]
      |> Req.get(Application.get_env(:skill_path, __MODULE__, []))
      |> handle(name)
    end
  end

  defp handle({:ok, %{status: 200, body: repos}}, _name) when is_list(repos), do: {:ok, repos}
  defp handle({:ok, %{status: 200}}, _name), do: {:error, "GitHub sent an answer we couldn't read. Try again later."}
  defp handle({:ok, %{status: 404}}, name), do: {:error, "No GitHub user called #{name}."}

  defp handle({:ok, %{status: status}}, _name) when status in [403, 429],
    do: {:error, "GitHub's rate limit for anonymous requests is reached. Try again in an hour, or skip GitHub."}

  defp handle({:ok, %{status: _status}}, _name), do: {:error, "GitHub had a problem. Try again later, or skip GitHub."}
  defp handle({:error, _exception}, _name), do: {:error, "GitHub didn't answer. Check your connection, or skip GitHub."}

  @doc """
  Skill claims from repositories: each language and topic that names a
  catalog skill. Forks are left out (someone else's code). The level comes
  from how many repositories use it: 1–2 beginner, 3–9 intermediate,
  10 or more advanced. Repository counts are weak evidence, so GitHub never
  claims expert.
  """
  @spec claims([map()], [Catalog.Skill.t()]) :: {:ok, [claim()], String.t()}
  def claims(repos, skills) do
    own = Enum.reject(repos, &(&1["fork"] == true))
    index = Catalog.name_index(skills)

    claims =
      own
      |> Enum.flat_map(fn repo -> Enum.uniq([repo["language"] | List.wrap(repo["topics"])]) end)
      |> Enum.flat_map(&List.wrap(Catalog.lookup(index, topic_name(&1))))
      |> Enum.frequencies_by(& &1)
      |> Enum.map(fn {skill, count} ->
        %{skill_id: skill.id, name: skill.name, level: level(count), evidence: evidence(count), source: :github}
      end)
      |> Enum.sort_by(&{Level.value(&1.level) * -1, &1.name})

    {:ok, claims, summary(own, claims)}
  end

  # Topics are lower-case with hyphens ("node-js"); catalog aliases cover most forms.
  defp topic_name(name) when is_binary(name), do: String.replace(name, "-", " ")
  defp topic_name(_name), do: nil

  defp level(count) when count >= 10, do: :advanced
  defp level(count) when count >= 3, do: :intermediate
  defp level(_count), do: :beginner

  defp evidence(1), do: "Used in 1 public repo on GitHub"
  defp evidence(count), do: "Used in #{count} public repos on GitHub"

  defp summary([], _claims), do: "GitHub: no public repos of your own."
  defp summary(repos, claims), do: "GitHub: #{length(repos)} repos, #{length(claims)} skills found."
end
