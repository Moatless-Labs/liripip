defmodule LiripipWeb.API.HabitJSON do
  @moduledoc """
  Habits as apps get them, with everything that is worked out from the rules.
  """

  alias Liripip.Habits.Icon
  alias LiripipWeb.HabitLive.TileColor

  def index(%{habits: habits, today: today, sort: sort}),
    do: %{data: Enum.map(habits, &data/1), today: today, sort: sort}

  def show(%{habit: habit}), do: %{data: data(habit)}

  defp data(%{urgency: urgency} = habit) do
    %{
      id: habit.id,
      name: habit.name,
      description: habit.description,
      icon: Icon.newest_name(habit.icon),
      type: habit.kind,
      interval_count: habit.interval_count,
      interval_unit: habit.interval_unit,
      schedule: habit.schedule,
      on_weekday: habit.on_weekday,
      on_day: habit.on_day,
      on_week: habit.on_week,
      on_month: habit.on_month,
      group_id: habit.group_id,
      archived_at: habit.archived_at,
      last_done_on: habit.last_completed_on,
      due_on: urgency.due_on,
      days_left: urgency.days_left,
      progress: Float.round(urgency.progress, 4),
      color: TileColor.hex(urgency.progress)
    }
  end
end
