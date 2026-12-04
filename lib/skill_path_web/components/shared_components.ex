defmodule SkillPathWeb.SharedComponents do
  @moduledoc """
  Small components used across pages: goal badges with their full title,
  row selection for bulk actions, and the confirmation dialog every delete
  goes through.
  """
  use Phoenix.Component

  import SkillPathWeb.CoreComponents, only: [icon: 1]

  alias Phoenix.LiveView.JS

  @doc """
  A goal's short label (G1) with its full title on hover and for screen
  readers.
  """
  attr :info, :map, required: true, doc: ~s(%{label: "G1", title: "Elixir backend developer"}, or nil)
  attr :size, :string, default: "badge-xs"

  def goal_badge(%{info: nil} = assigns), do: ~H""

  def goal_badge(assigns) do
    ~H"""
    <span class="tooltip tooltip-top" data-tip={@info.title}>
      <span class={["badge badge-primary", @size]} title={@info.title} aria-hidden="true">{@info.label}</span>
      <span class="sr-only">Goal {@info.label}: {@info.title}</span>
    </span>
    """
  end

  @doc "A key that spells out each goal label, for example G1 = Elixir backend developer."
  attr :goals, :map, required: true, doc: "goal id to %{label, title}"
  attr :id, :string, required: true

  def goal_key(assigns) do
    assigns = assign(assigns, :entries, assigns.goals |> Map.values() |> Enum.sort_by(& &1.label))

    ~H"""
    <dl :if={@entries != []} class="flex flex-wrap gap-x-4 gap-y-1 text-xs" id={@id}>
      <div :for={entry <- @entries} class="flex items-center gap-1">
        <dt class="badge badge-primary badge-xs">{entry.label}</dt>
        <dd class="text-base-content/80">{entry.title}</dd>
      </div>
    </dl>
    """
  end

  @doc "A checkbox that selects one row for a bulk action."
  attr :list, :string, required: true, doc: "which selection: skills, gaps or goals"
  attr :id, :integer, required: true
  attr :selected, :any, required: true, doc: "MapSet of selected ids"
  attr :label, :string, required: true

  def select_box(assigns) do
    ~H"""
    <input
      type="checkbox"
      class="checkbox checkbox-sm"
      checked={MapSet.member?(@selected, @id)}
      phx-click="toggle_select"
      phx-value-list={@list}
      phx-value-id={@id}
      aria-label={"Select #{@label}"}
      id={"select-#{@list}-#{@id}"}
    />
    """
  end

  @doc "A checkbox that selects or clears every row of a list."
  attr :list, :string, required: true
  attr :selected, :any, required: true
  attr :total, :integer, required: true
  attr :label, :string, required: true

  def select_all_box(assigns) do
    ~H"""
    <input
      type="checkbox"
      class="checkbox checkbox-sm"
      checked={@total > 0 and MapSet.size(@selected) == @total}
      phx-click={if MapSet.size(@selected) == @total, do: "clear_selection", else: "select_all"}
      phx-value-list={@list}
      aria-label={@label}
      id={"select-all-#{@list}"}
    />
    """
  end

  @doc "The bar that appears while rows are selected, with the bulk actions."
  attr :list, :string, required: true
  attr :selected, :any, required: true
  attr :noun, :string, required: true, doc: "plural noun, for example \"skills\""
  slot :inner_block, required: true, doc: "the bulk action buttons"

  def bulk_bar(assigns) do
    ~H"""
    <div
      :if={MapSet.size(@selected) > 0}
      class="flex flex-wrap items-center gap-2 rounded-box bg-base-200 px-3 py-2 text-sm"
      id={"bulk-#{@list}"}
      role="region"
      aria-label={"Bulk actions for #{@noun}"}
    >
      <span class="font-medium" aria-live="polite">{MapSet.size(@selected)} {@noun} selected</span>
      <span class="flex-1"></span>
      {render_slot(@inner_block)}
      <button
        type="button"
        class="btn btn-xs btn-ghost"
        phx-click="clear_selection"
        phx-value-list={@list}
      >
        Clear selection
      </button>
    </div>
    """
  end

  @doc """
  The confirmation dialog. `confirm` is nil (closed) or a map with
  `title`, `body`, `items` (names to list) and `confirm_label`. Escape,
  the backdrop and Cancel close it; focus stays inside while it is open.
  """
  attr :confirm, :map, default: nil

  def confirm_modal(%{confirm: nil} = assigns), do: ~H""

  def confirm_modal(assigns) do
    ~H"""
    <div
      id="confirm-modal"
      class="modal modal-open"
      role="dialog"
      aria-modal="true"
      aria-labelledby="confirm-title"
      aria-describedby="confirm-body"
      phx-window-keydown="cancel_confirm"
      phx-key="Escape"
    >
      <.focus_wrap
        id="confirm-wrap"
        class="modal-box"
        phx-mounted={JS.focus_first(to: "#confirm-wrap")}
      >
        <h2 class="flex items-center gap-2 text-lg font-semibold" id="confirm-title">
          <.icon name="hero-exclamation-triangle" class="size-5 text-error" /> {@confirm.title}
        </h2>
        <p class="mt-2 text-sm" id="confirm-body">{@confirm.body}</p>
        <ul
          :if={@confirm.items != []}
          class="mt-3 max-h-48 list-disc space-y-0.5 overflow-y-auto pl-6 text-sm"
        >
          <li :for={item <- Enum.take(@confirm.items, 12)}>{item}</li>
          <li :if={length(@confirm.items) > 12} class="list-none text-base-content/75">
            …and {length(@confirm.items) - 12} more
          </li>
        </ul>
        <div class="modal-action">
          <button type="button" class="btn btn-ghost" phx-click="cancel_confirm" id="confirm-cancel">Cancel</button>
          <button type="button" class="btn btn-error" phx-click="confirm" id="confirm-ok">
            {@confirm.confirm_label}
          </button>
        </div>
      </.focus_wrap>
      <div class="modal-backdrop" phx-click="cancel_confirm" aria-hidden="true"></div>
    </div>
    """
  end
end
