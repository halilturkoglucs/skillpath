defmodule SkillPathWeb.ImportComponents do
  @moduledoc """
  Components for adding sources (uploaded files and GitHub) to a profile,
  shared by onboarding and the Sources page. Pair with
  `SkillPathWeb.ImportFlow`, which manages the assigns they read.
  """
  use SkillPathWeb, :html

  attr :uploads, :map, required: true
  attr :imports, :map, required: true
  attr :github, :map, required: true

  @doc "File upload and GitHub fields, inside a form with the `:docs` upload."
  def sources(assigns) do
    ~H"""
    <div class="space-y-3 rounded-box border border-base-300 p-3" id="sources">
      <div>
        <h3 class="text-sm font-semibold">Add files or GitHub (optional)</h3>
        <p class="text-xs text-base-content/80">
          A CV, a LinkedIn or Proxify PDF export, notes, or a skills CSV (skill,level). Up to 3 files,
          5 MB each. Files are read once and not stored. Nothing is fetched from LinkedIn or Proxify.
        </p>
      </div>
      <label
        class="flex cursor-pointer flex-col items-center gap-1 rounded-box border-2 border-dashed border-base-content/25 p-4 text-sm transition hover:border-primary hover:bg-primary/5 focus-within:border-primary"
        phx-drop-target={@uploads.docs.ref}
      >
        <.icon name="hero-arrow-up-tray" class="size-5" />
        <span>Drop files here or <span class="link link-primary">choose files</span></span>
        <span class="text-xs text-base-content/75">PDF, Word (.docx), text, Markdown or CSV</span>
        <.live_file_input upload={@uploads.docs} class="sr-only" />
      </label>
      <p :for={err <- upload_errors(@uploads.docs)} class="text-sm text-error" role="alert">
        {upload_error(err)}
      </p>
      <ul
        :if={@uploads.docs.entries != [] or @imports.files != []}
        class="space-y-1 text-sm"
        id="upload-list"
      >
        <li
          :for={entry <- @uploads.docs.entries}
          class="flex items-center gap-2"
          id={"upload-#{entry.ref}"}
        >
          <.icon name="hero-document-text" class="size-4 shrink-0" />
          <span class="min-w-0 flex-1 truncate">{entry.client_name}</span>
          <span
            :if={upload_errors(@uploads.docs, entry) == []}
            class="text-xs text-base-content/80"
            role="status"
          >
            Uploading {entry.progress}%
          </span>
          <progress
            :if={upload_errors(@uploads.docs, entry) == []}
            class="progress progress-primary w-20"
            value={entry.progress}
            max="100"
            aria-label={"Uploading #{entry.client_name}"}
          ></progress>
          <span :for={err <- upload_errors(@uploads.docs, entry)} class="text-xs text-error">{upload_error(
            err
          )}</span>
          <button
            type="button"
            class="btn btn-ghost btn-xs"
            phx-click="cancel_upload"
            phx-value-ref={entry.ref}
            aria-label={"Remove #{entry.client_name}"}
          >
            <.icon name="hero-x-mark" class="size-4" />
          </button>
        </li>
        <li :for={file <- @imports.files} class="flex items-center gap-2" id={"imported-#{file.name}"}>
          <.icon name="hero-check-circle" class="size-4 shrink-0 text-success" />
          <span class="min-w-0 flex-1 truncate">{file.name} · read, {file.detail}</span>
          <button
            type="button"
            class="btn btn-ghost btn-xs"
            phx-click="remove_import"
            phx-value-name={file.name}
            aria-label={"Remove #{file.name}"}
          >
            <.icon name="hero-x-mark" class="size-4" />
          </button>
        </li>
      </ul>
      <ul
        :if={@imports.errors != []}
        class="space-y-1 text-sm text-error"
        id="upload-errors"
        role="alert"
      >
        <li :for={error <- @imports.errors} class="flex items-start gap-2">
          <.icon name="hero-exclamation-circle" class="mt-0.5 size-4 shrink-0" /> {error}
        </li>
      </ul>
      <label class="flex flex-col gap-1 text-sm" for="github">
        GitHub user name or profile link
        <input
          type="text"
          name="github"
          id="github"
          value={@github.name}
          maxlength="100"
          autocomplete="off"
          spellcheck="false"
          class="input input-sm w-full sm:w-80"
          placeholder="octocat or https://github.com/octocat"
        />
        <span class="text-xs text-base-content/75">
          Reads your public repos' languages and topics from api.github.com. No sign-in.
        </span>
      </label>
    </div>
    """
  end

  defp upload_error(:too_large), do: "That file is over 5 MB."
  defp upload_error(:too_many_files), do: "Up to 3 files at a time."
  defp upload_error(:not_accepted), do: "Only PDF, Word (.docx), text, Markdown or CSV files."
  defp upload_error(_other), do: "That file couldn't be uploaded. Try again."

  attr :imports, :map, required: true
  attr :github, :map, required: true

  @doc "What was read from files and GitHub, and what couldn't be."
  def import_summary(assigns) do
    assigns = assign(assigns, :errors, assigns.imports.errors ++ github_error(assigns.github))

    ~H"""
    <div :if={@imports.files != [] or @github.state != :none or @errors != []} class="mt-2 space-y-2">
      <p
        class="flex flex-wrap items-center gap-x-3 gap-y-1 text-sm text-base-content/85"
        id="import-summary"
      >
        <span :for={file <- @imports.files} class="inline-flex items-center gap-1">
          <.icon name="hero-document-check-mini" class="size-4 text-success" /> {file.name}: {file.detail}
        </span>
        <span :if={@github.state == :loading} class="inline-flex items-center gap-1" role="status">
          <span class="loading loading-spinner loading-xs"></span> Reading your GitHub repos…
        </span>
        <span :if={@github.summary} class="inline-flex items-center gap-1">
          <.icon name="hero-code-bracket-mini" class="size-4 text-success" /> {@github.summary}
        </span>
      </p>
      <div
        :if={@errors != []}
        class="alert alert-warning alert-soft items-start text-sm"
        role="status"
        id="import-errors"
      >
        <.icon name="hero-exclamation-triangle" class="size-5" />
        <ul>
          <li :for={error <- @errors}>{error}</li>
        </ul>
      </div>
    </div>
    """
  end

  defp github_error(%{state: {:error, message}}), do: [message]
  defp github_error(_github), do: []

  attr :id, :string, required: true
  attr :skill, :map, required: true, doc: "a claim: skill_id, level, and optional evidence and note"
  attr :name, :string, required: true

  @doc """
  One skill to keep or untick, with its level, evidence and any conflict
  between sources. Read the choices back with `SkillPathWeb.ImportFlow.picked_skills/2`.
  """
  def claim_row(assigns) do
    ~H"""
    <div class="flex flex-wrap items-center gap-3 rounded-box border border-base-300 p-2" id={@id}>
      <input type="hidden" name={"skills[#{@skill.skill_id}][on]"} value="false" />
      <input
        type="checkbox"
        class="checkbox checkbox-sm"
        name={"skills[#{@skill.skill_id}][on]"}
        value="true"
        checked
        id={"keep-skill-#{@skill.skill_id}"}
      />
      <label for={"keep-skill-#{@skill.skill_id}"} class="min-w-32 flex-1 font-medium">
        {@name}
        <span :if={@skill[:evidence]} class="block text-xs font-normal text-base-content/75">{@skill[
          :evidence
        ]}</span>
        <span
          :if={@skill[:note]}
          class="mt-0.5 flex items-center gap-1 text-xs font-normal text-warning"
        >
          <.icon name="hero-arrows-right-left-mini" class="size-3" /> {@skill[:note]}
        </span>
      </label>
      <label class="sr-only" for={"level-#{@skill.skill_id}"}>Level for {@name}</label>
      <select
        name={"skills[#{@skill.skill_id}][level]"}
        id={"level-#{@skill.skill_id}"}
        class="select select-sm w-36"
      >
        {Phoenix.HTML.Form.options_for_select(SkillPath.Profiles.Level.options(), @skill.level)}
      </select>
    </div>
    """
  end
end
