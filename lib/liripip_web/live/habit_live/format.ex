defmodule LiripipWeb.HabitLive.Format do
  @moduledoc """
  Words for dates and intervals.
  """

  def time_left(%{days_left: 0}), do: "Due today"
  def time_left(%{days_left: days}) when days > 0, do: "#{count(days, "day")} left"
  def time_left(%{days_left: days}), do: "#{count(-days, "day")} overdue"

  def interval(%{kind: :once}), do: "Once"
  def interval(%{interval_count: 1, interval_unit: unit}), do: "Every #{unit}"
  def interval(%{interval_count: n, interval_unit: unit}), do: "Every #{count(n, "#{unit}")}"

  def days(count), do: count(count, "day")
  def times(count), do: count(count, "time")

  @days_in %{day: 1, week: 7, month: 30.4375, year: 365.25}
  @smaller %{year: :month, month: :week, week: :day}

  @doc """
  An average number of days in the unit of the habit, to compare it with what
  was set. Uses a smaller unit for less than one of those.
  """
  def average(days, unit) do
    amount = Float.round(days / @days_in[unit], 1)

    cond do
      amount < 1 and unit != :day -> average(days, @smaller[unit])
      amount == 1 -> "every #{unit}"
      amount == trunc(amount) -> "every #{trunc(amount)} #{unit}s"
      true -> "every #{amount} #{unit}s"
    end
  end

  def days_ago(0), do: "today"
  def days_ago(1), do: "yesterday"
  def days_ago(days), do: "#{days} days ago"

  def date(date), do: Calendar.strftime(date, "%b %-d, %Y")

  def last_done(%{last_completed_on: nil}), do: "Not yet"

  def last_done(%{last_completed_on: date, urgency: %{days_since: days}}),
    do: "#{date(date)} (#{days_ago(days)})"

  @doc """
  When a habit in the archive was due and done, in one line.
  """
  def summary(%{kind: :once, last_completed_on: nil} = habit),
    do: "Once, due #{date(habit.due_on)}"

  def summary(%{kind: :once} = habit), do: "Once, done #{date(habit.last_completed_on)}"
  def summary(habit), do: "#{interval(habit)}, last done #{date(habit.last_completed_on)}"

  def confirm_delete(%{kind: :once} = item),
    do: "Delete \u201C#{item.name}\u201D? This can't be undone."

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
