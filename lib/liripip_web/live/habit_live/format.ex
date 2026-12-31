defmodule LiripipWeb.HabitLive.Format do
  @moduledoc """
  Words for dates and intervals.
  """

  def time_left(%{days_left: 0}), do: "Due today"
  def time_left(%{days_left: days}) when days > 0, do: "#{count(days, "day")} left"
  def time_left(%{days_left: days}), do: "#{count(-days, "day")} overdue"

  def interval(%{interval_count: 1, interval_unit: unit}), do: "Every #{unit}"
  def interval(%{interval_count: n, interval_unit: unit}), do: "Every #{count(n, "#{unit}")}"

  def days_ago(0), do: "today"
  def days_ago(1), do: "yesterday"
  def days_ago(days), do: "#{days} days ago"

  def date(date), do: Calendar.strftime(date, "%b %-d, %Y")

  def confirm_delete(habit),
    do: "Delete \u201C#{habit.name}\u201D and its history? This can't be undone."

  def habit_count(%{habit_count: 0}), do: "No habits"
  def habit_count(%{habit_count: n, archived_count: 0}), do: count(n, "habit")
  def habit_count(%{habit_count: n, archived_count: a}), do: "#{count(n, "habit")}, #{a} archived"

  def confirm_delete_group(%{name: name, habit_count: count}) do
    habits =
      case count do
        0 -> "It has no habits."
        1 -> "Its habit stays and becomes ungrouped."
        n -> "Its #{n} habits stay and become ungrouped."
      end

    "Delete the group \u201C#{name}\u201D? #{habits}"
  end

  defp count(1, noun), do: "1 #{noun}"
  defp count(n, noun), do: "#{n} #{noun}s"
end
