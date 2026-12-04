defmodule SkillPathWeb.AssistantComponents do
  @moduledoc """
  The assistant box above each profile tab: the learner types a request,
  the AI (or the rules) proposes changes, and the learner ticks the ones
  to apply. See `SkillPath.Assistant`.
  """
  use SkillPathWeb, :html

  import SkillPathWeb.SharedComponents, only: [ai_status: 1]

  alias SkillPath.Assistant

  @examples %{
    "profile" => "add Rust as beginner, remove jQuery, 45 minutes a day",
    "goals" => "add goal: ship a CLI in Rust, add Kubernetes to my goal",
    "gaps" => "I already know Docker, I don't need OTP",
    "path" => "pause my path, 3 days a week, update the path"
  }

  attr :section, :string, required: true, doc: "the open tab"
  attr :ai, :map, default: nil, doc: "the tab's assistant job from `@ai`"

  def assistant_box(assigns) do
    assigns =
      assign(assigns,
        example: @examples[assigns.section],
        proposal: match?(%{state: :done, value: %{actions: _}}, assigns.ai) && assigns.ai.value,
        busy?: match?(%{state: :running}, assigns.ai)
      )

    ~H"""
    <section
      class="rounded-box border border-base-300 bg-base-100 p-3"
      id="assistant"
      aria-label="Ask in your own words"
    >
      <.form
        for={%{}}
        as={:assistant}
        id="assistant-form"
        phx-submit="assistant"
        class="flex flex-wrap items-end gap-2"
      >
        <input type="hidden" name="assistant[section]" value={@section} />
        <label class="flex min-w-60 flex-1 flex-col gap-1 text-sm" for="assistant-text">
          <span class="flex items-center gap-1 font-medium">
            <.icon name="hero-sparkles" class="size-4 text-primary" /> Ask in your own words
          </span>
          <input
            type="text"
            name="assistant[text]"
            id="assistant-text"
            maxlength={Assistant.max_text()}
            autocomplete="off"
            class="input input-sm w-full"
            placeholder={"For example: " <> @example}
          />
        </label>
        <button
          class="btn btn-sm btn-primary"
          id="assistant-submit"
          disabled={@busy?}
          phx-disable-with="Reading…"
        >
          Propose changes
        </button>
      </.form>
      <p class="mt-1 text-xs text-base-content/75">
        Nothing changes until you pick what to apply. Up to {Assistant.per_hour()} requests an hour.
      </p>

      <div class="mt-2">
        <.ai_status
          id="assistant-status"
          status={@ai}
          label="your changes"
          retry="assistant_retry"
          retry_value={@section}
        />
      </div>

      <div :if={@proposal} class="mt-2 space-y-2">
        <p :if={@proposal.message} class="text-sm" id="assistant-message">{@proposal.message}</p>
        <.form
          :if={@proposal.actions != []}
          for={%{}}
          id="assistant-apply-form"
          phx-submit="assistant_apply"
          class="space-y-2"
        >
          <input type="hidden" name="section" value={@section} />
          <ul class="space-y-1" id="assistant-proposal">
            <li
              :for={{action, i} <- Enum.with_index(@proposal.actions)}
              class="flex items-center gap-2 text-sm"
            >
              <input
                type="checkbox"
                class="checkbox checkbox-sm"
                name="pick[]"
                value={i}
                id={"assistant-pick-#{i}"}
                checked={!action.destructive?}
              />
              <label for={"assistant-pick-#{i}"} class="flex-1">{action.label}</label>
              <span :if={action.destructive?} class="badge badge-sm border-warning/60 bg-warning/15">removes</span>
            </li>
          </ul>
          <div class="flex gap-2">
            <button class="btn btn-sm btn-primary" id="assistant-apply">Apply selected</button>
            <button
              type="button"
              class="btn btn-sm btn-ghost"
              phx-click="assistant_discard"
              phx-value-id={@section}
              id="assistant-discard"
            >
              Discard
            </button>
          </div>
        </.form>
        <ul
          :if={@proposal.rejected != []}
          class="space-y-0.5 text-xs text-base-content/80"
          id="assistant-rejected"
          aria-label="Left out"
        >
          <li :for={note <- @proposal.rejected} class="flex gap-1">
            <.icon name="hero-information-circle-mini" class="size-4 shrink-0" /> {note}
          </li>
        </ul>
        <p
          :if={@proposal.actions == [] and is_nil(@proposal.message)}
          class="text-sm"
          id="assistant-nothing"
        >
          Nothing to change from that. Try for example: {@example}.
        </p>
      </div>
    </section>
    """
  end
end
