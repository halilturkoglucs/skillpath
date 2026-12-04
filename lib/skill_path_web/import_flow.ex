defmodule SkillPathWeb.ImportFlow do
  @moduledoc """
  LiveView helpers for reading a learner's sources: up to 3 uploaded
  files (`SkillPath.Imports.Document`) and public GitHub repos
  (`SkillPath.Imports.GitHub`, fetched in the background with
  `start_async(:github, ...)`). Used by onboarding and the Sources page;
  the LiveView forwards `handle_async(:github, ...)` to `put_github/2`.

  Assigns: `:imports` (see `SkillPath.Imports.state/0`) and `:github`
  (`%{name, state: :none | :loading | :done | {:error, message}, claims,
  summary}`). The socket must have `:catalog` assigned.
  """
  import Phoenix.Component, only: [assign: 3, update: 3]
  import Phoenix.LiveView

  alias Phoenix.LiveView.Socket
  alias SkillPath.AI.Cast
  alias SkillPath.Imports
  alias SkillPath.Imports.Document
  alias SkillPath.Imports.GitHub

  @max_files 3
  @max_file_bytes 5_000_000

  @doc "Assigns empty import state and allows the `:docs` upload."
  @spec init_imports(Socket.t()) :: Socket.t()
  def init_imports(socket) do
    socket
    |> assign(:imports, %{files: [], texts: [], claims: [], unknown: [], errors: []})
    |> assign(:github, %{name: nil, state: :none, claims: [], summary: nil})
    |> allow_upload(:docs,
      accept: ~w(.pdf .docx .txt .md .csv),
      max_entries: @max_files,
      max_file_size: @max_file_bytes,
      auto_upload: true,
      progress: &read_when_uploaded/3
    )
  end

  # Each file is read as soon as it has uploaded, so the learner sees at
  # once whether it worked; LiveView deletes the temporary file afterwards.
  defp read_when_uploaded(:docs, %{done?: true} = entry, socket) do
    read = consume_uploaded_entry(socket, entry, fn %{path: path} -> {:ok, Document.read(path, entry.client_name)} end)
    {:noreply, update(socket, :imports, &Imports.add_reads(&1, [read], socket.assigns.catalog))}
  end

  defp read_when_uploaded(:docs, _entry, socket), do: {:noreply, socket}

  @doc "Reads the uploaded files into `:imports`; LiveView deletes them afterwards."
  @spec read_uploads(Socket.t()) :: Socket.t()
  def read_uploads(socket) do
    reads =
      consume_uploaded_entries(socket, :docs, fn %{path: path}, entry -> {:ok, Document.read(path, entry.client_name)} end)

    update(socket, :imports, &Imports.add_reads(&1, reads, socket.assigns.catalog))
  end

  @doc """
  Starts reading GitHub for a name or profile link; a blank input clears
  GitHub. The same name already read is not fetched again. An invalid
  name returns an error before anything is sent.
  """
  @spec fetch_github(Socket.t(), String.t()) ::
          {:ok, Socket.t()} | {:error, String.t()}
  def fetch_github(socket, ""), do: {:ok, assign(socket, :github, %{name: nil, state: :none, claims: [], summary: nil})}

  def fetch_github(socket, input) do
    with {:ok, name} <- GitHub.username(input) do
      if socket.assigns.github.name == name and socket.assigns.github.state != :none do
        {:ok, socket}
      else
        catalog = socket.assigns.catalog

        {:ok,
         socket
         |> assign(:github, %{name: name, state: :loading, claims: [], summary: nil})
         |> start_async(:github, fn ->
           with {:ok, repos} <- GitHub.fetch(name), do: GitHub.claims(repos, catalog)
         end)}
      end
    end
  end

  @doc "Puts the result of the `:github` async task into `:github`."
  @spec put_github(Socket.t(), {:ok, term()} | {:exit, term()}) :: Socket.t()
  def put_github(socket, {:ok, {:ok, claims, summary}}),
    do: update(socket, :github, &%{&1 | state: :done, claims: claims, summary: summary})

  def put_github(socket, {:ok, {:error, message}}), do: github_failed(socket, message)

  def put_github(socket, {:exit, _reason}),
    do: github_failed(socket, "GitHub didn't answer. Check your connection, or skip GitHub.")

  defp github_failed(socket, message),
    do: update(socket, :github, &%{&1 | state: {:error, message}, claims: [], summary: nil})

  @doc "The text read from files, each under its file name, after `extra` (pasted text)."
  @spec source_text(map(), String.t()) :: String.t()
  def source_text(%{imports: imports}, extra) do
    [extra | Enum.map(imports.texts, fn {name, text} -> "From #{name}:\n#{text}" end)]
    |> Enum.reject(&(&1 == ""))
    |> Enum.join("\n\n")
  end

  @doc "Claims from CSV files and GitHub, ready for `SkillPath.Imports.merge/2`."
  @spec claims(map()) :: [Imports.claim()]
  def claims(%{imports: imports, github: github}), do: imports.claims ++ github.claims

  @doc """
  The skills the learner kept from `claim_row/1` rows. Only skills that
  were offered can come back, whatever the form sends, and levels are
  re-checked (an unknown level keeps the offered one).
  """
  @spec picked_skills(map(), [map()]) :: [%{skill_id: pos_integer(), level: atom(), evidence: String.t() | nil}]
  def picked_skills(params, offered) do
    picked = Map.get(params, "skills", %{})

    for skill <- offered,
        %{"on" => "true"} = row <- [picked[to_string(skill.skill_id)] || %{}],
        do: %{skill_id: skill.skill_id, level: Cast.level(row["level"]) || skill.level, evidence: skill[:evidence]}
  end
end
