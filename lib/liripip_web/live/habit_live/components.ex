defmodule LiripipWeb.HabitLive.Components do
  @moduledoc """
  The parts of the habits page.
  """
  use LiripipWeb, :html

  alias LiripipWeb.HabitLive.{Format, TileColor}

  @doc """
  A habit as a colored tile. The tail along the bottom grows with the time
  since the habit was last done, so urgency never depends on color alone.
  """
  attr :habit, Liripip.Habits.Habit, required: true
  attr :rest, :global

  def tile(assigns) do
    ~H"""
    <button
      type="button"
      class="tile"
      style={"--tile-color: #{TileColor.css(@habit.urgency.progress)}; --tail: #{TileColor.percent(@habit.urgency.progress)}%"}
      {@rest}
    >
      <span class="tile-name">{@habit.name}</span>
      <span class="tile-time">{Format.time_left(@habit.urgency)}</span>
      <span class="tile-tail" aria-hidden="true"></span>
    </button>
    """
  end

  @doc """
  The fields shared by the forms for new and existing habits.
  """
  attr :form, Phoenix.HTML.Form, required: true

  def habit_fields(assigns) do
    ~H"""
    <.input
      field={@form[:name]}
      label="What do you want to keep up with?"
      placeholder="Call mom"
      autocomplete="off"
      maxlength="100"
      required
      phx-mounted={JS.focus()}
    />
    <fieldset>
      <legend class="label">How often, at least?</legend>
      <div class="grid grid-cols-[6rem_1fr] gap-2">
        <.input
          field={@form[:interval_count]}
          type="number"
          min="1"
          max="999"
          aria-label="Number"
          required
        />
        <.input
          field={@form[:interval_unit]}
          type="select"
          options={[Days: "day", Weeks: "week", Months: "month", Years: "year"]}
          aria-label="Unit"
        />
      </div>
    </fieldset>
    """
  end

  @doc """
  A dialog over the page. Escape, the close button and clicking outside all
  go to `close`.
  """
  attr :id, :string, required: true
  attr :title, :string, required: true
  attr :close, :string, required: true
  slot :inner_block, required: true

  def dialog(assigns) do
    ~H"""
    <div class="dialog-backdrop" phx-window-keydown={JS.patch(@close)} phx-key="Escape">
      <.focus_wrap
        id={@id}
        role="dialog"
        aria-modal="true"
        aria-labelledby={"#{@id}-title"}
        class="dialog"
        phx-click-away={JS.patch(@close)}
      >
        <div class="mb-4 flex items-start justify-between gap-4">
          <h2 id={"#{@id}-title"} class="text-2xl font-bold">{@title}</h2>
          <.link patch={@close} aria-label="Close" class="order-last p-1">
            <.icon name="hero-x-mark" class="size-6" />
          </.link>
        </div>
        {render_slot(@inner_block)}
      </.focus_wrap>
    </div>
    """
  end
end
