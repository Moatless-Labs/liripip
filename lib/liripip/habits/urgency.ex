defmodule Liripip.Habits.Urgency do
  @moduledoc """
  How close a habit is to being due, or how far past it.

  The due date of a habit that repeats counts from the most recent completion, so
  doing something early never banks extra time.
  """

  alias Liripip.Habits.Habit

  @enforce_keys [:due_on, :days_left, :days_since, :progress]
  defstruct [:due_on, :days_left, :days_since, :progress]

  @doc """
  Calculates the urgency of a habit on the given day.

  `progress` is the share of the interval that has passed: 0.0 on the day the
  habit was done, 1.0 on the day it is due, and more once it is overdue.

  For something to do once, that is the time since it was added, and 0.0 when it
  is done. `days_since` the last completion is `nil` if there is none.
  """
  def new(%Habit{kind: :once} = habit, %Date{} = today) do
    last = habit.last_completed_on

    %__MODULE__{
      due_on: habit.due_on,
      days_left: Date.diff(habit.due_on, today),
      days_since: last && max(Date.diff(today, last), 0),
      progress: if(last, do: 0.0, else: progress_once(habit, today))
    }
  end

  def new(%Habit{last_completed_on: %Date{} = last} = habit, %Date{} = today) do
    due_on = due_on(habit, last)
    # Moving to an earlier timezone can put the last completion in the future
    days_since = max(Date.diff(today, last), 0)

    %__MODULE__{
      due_on: due_on,
      days_left: Date.diff(due_on, today),
      days_since: days_since,
      progress: days_since / Date.diff(due_on, last)
    }
  end

  defp progress_once(%{added_on: added_on, due_on: due_on}, today) do
    days = max(Date.diff(today, added_on), 0)

    case Date.diff(due_on, added_on) do
      # Due on the day it was added, and from then on as if it had been one day
      0 -> 1.0 + days
      total -> days / total
    end
  end

  @doc """
  The day that comes one interval after `last`.

  Months and years follow the calendar: three months from January 15 is April
  15, and one month from January 31 is the last day of February.
  """
  def due_on(%{interval_unit: unit, interval_count: count}, last) do
    Date.shift(last, [{unit, count}])
  end
end
