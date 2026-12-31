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
end
