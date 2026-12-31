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

  defp count(1, noun), do: "1 #{noun}"
  defp count(n, noun), do: "#{n} #{noun}s"
end
