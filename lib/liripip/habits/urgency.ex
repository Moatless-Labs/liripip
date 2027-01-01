defmodule Liripip.Habits.Urgency do
  @moduledoc """
  How close a habit is to being due, or how far past it.

  The due date of a habit with an interval counts from the most recent completion, so
  doing something early never banks extra time.
  """

  alias Liripip.Habits.{Habit, Schedule}

  @enforce_keys [:due_on, :days_left, :days_since, :progress]
  defstruct [:due_on, :days_left, :days_since, :progress, dates_missed: 0]

  @doc """
  Calculates the urgency of a habit on the given day.

  `progress` is the share of the interval that has passed: 0.0 on the day the
  habit was done, 1.0 on the day it is due, and more once it is overdue.

  For something to do once, that is the time since it was added, and 0.0 when it
  is done. `days_since` the last completion is `nil` if there is none.

  A schedule needs all days on which the habit was done. Its progress is that from
  the last of them to the due date, or from the day it was chosen if there are
  none. `dates_missed` are those before today that were left out.
  """
  def new(habit, today, days \\ [])

  def new(%Habit{kind: :schedule} = habit, %Date{} = today, days) do
    last = habit.last_completed_on
    due_on = Schedule.next(habit, Schedule.settled(habit, habit.scheduled_on, days))

    %__MODULE__{
      due_on: due_on,
      days_left: Date.diff(due_on, today),
      days_since: last && max(Date.diff(today, last), 0),
      progress: progress(last || habit.scheduled_on, due_on, today),
      dates_missed: Schedule.count_missed(habit, due_on, today)
    }
  end

  def new(%Habit{kind: :once} = habit, %Date{} = today, _days) do
    last = habit.last_completed_on

    %__MODULE__{
      due_on: habit.due_on,
      days_left: Date.diff(habit.due_on, today),
      days_since: last && max(Date.diff(today, last), 0),
      progress: if(last, do: 0.0, else: progress(habit.added_on, habit.due_on, today))
    }
  end

  def new(%Habit{last_completed_on: %Date{} = last} = habit, %Date{} = today, _days) do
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

  defp progress(start, due_on, today) do
    days = max(Date.diff(today, start), 0)

    case Date.diff(due_on, start) do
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
