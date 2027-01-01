defmodule Liripip.Habits.Schedule do
  @moduledoc """
  Due dates that follow the calendar. The `schedule` of a habit is one of:

    * `:weekly` - each `on_weekday`, from 1 for Monday to 7 for Sunday
    * `:monthly` - the `on_day` of each month
    * `:monthly_weekday` - the `on_week`th `on_weekday` of each month
    * `:yearly` - the `on_day` of the `on_month` of each year

  Where there is no such day, the last one before it counts. So day 31 is the
  last day of each month, and the fifth Friday is the last Friday.

  ## Which dates are settled

  Doing it settles the dates that have passed. If there are none to settle, it
  counts for the coming date, but never for a later one. So doing it early twice
  skips nothing, and doing it late doesn't move the dates after it.
  """

  @fields %{
    weekly: [:on_weekday],
    monthly: [:on_day],
    monthly_weekday: [:on_week, :on_weekday],
    yearly: [:on_month, :on_day]
  }

  @doc """
  The fields that a kind of schedule needs.
  """
  def fields(kind), do: Map.get(@fields, kind, [])

  @doc """
  The first date after the given one.
  """
  def next(schedule, date) do
    this = date_around(schedule, date)
    if Date.after?(this, date), do: this, else: date_around(schedule, shift(schedule, date, 1))
  end

  @doc """
  The last date up to and including the given one.
  """
  def latest(schedule, date) do
    this = date_around(schedule, date)
    if Date.after?(this, date), do: date_around(schedule, shift(schedule, date, -1)), else: this
  end

  @doc """
  The latest date that is settled, if only those from `start` on have to be and
  it was done on the given days. Earlier days don't count, because that could
  silently skip the first date.
  """
  def settled(schedule, start, days) do
    days
    |> Enum.reject(&Date.before?(&1, start))
    |> Enum.sort(Date)
    |> Enum.reduce(latest(schedule, Date.add(start, -1)), &settle(schedule, &2, &1))
  end

  @doc """
  The latest date that is settled once it is also done on `day`.
  """
  def settle(schedule, settled, day) do
    next = next(schedule, settled)

    cond do
      not Date.after?(day, settled) -> settled
      Date.before?(day, next) -> next
      true -> latest(schedule, day)
    end
  end

  @doc """
  Counts the dates from `due_on` on that have passed, without that of today.
  """
  def count_missed(schedule, due_on, today) do
    due_on
    |> Stream.iterate(&next(schedule, &1))
    |> Enum.take_while(&Date.before?(&1, today))
    |> length()
  end

  # The date in the same week, month or year
  defp date_around(%{schedule: :weekly, on_weekday: weekday}, date),
    do: date |> Date.beginning_of_week() |> Date.add(weekday - 1)

  defp date_around(%{schedule: :monthly, on_day: day}, date),
    do: %{date | day: min(day, Date.days_in_month(date))}

  defp date_around(%{schedule: :yearly, on_month: month, on_day: day}, date) do
    first = %{date | month: month, day: 1}
    %{first | day: min(day, Date.days_in_month(first))}
  end

  defp date_around(%{schedule: :monthly_weekday, on_week: week, on_weekday: weekday}, date) do
    first = Date.beginning_of_month(date)
    days = Integer.mod(weekday - Date.day_of_week(first), 7) + 7 * (week - 1)
    # Only the fifth can be missing
    Date.add(first, if(days < Date.days_in_month(date), do: days, else: days - 7))
  end

  defp shift(%{schedule: :weekly}, date, by), do: Date.add(date, 7 * by)
  defp shift(%{schedule: :yearly}, date, by), do: Date.shift(date, year: by)
  defp shift(_monthly, date, by), do: Date.shift(date, month: by)
end
