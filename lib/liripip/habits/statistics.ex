defmodule Liripip.Habits.Statistics do
  @moduledoc """
  How a habit is really going, worked out from its completions.

  A *gap* is the time from one completion to the next. It is judged by the
  interval that applied on the day of the later one, because that is what its
  tile showed. The first completion ends no gap.

  Gaps that the habit partly spent in the archive don't count, since nobody
  expected it to be done then.
  """

  alias Liripip.Habits.Urgency

  @doc """
  Returns the gaps between the given days, oldest first.
  """
  def gaps(habit, completed_on, past_intervals, archive_periods) do
    completed_on
    |> Enum.sort(Date)
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.map(fn [from, to] ->
      due_on = habit |> interval_on(past_intervals, to) |> Urgency.due_on(from)

      %{
        from: from,
        to: to,
        days: Date.diff(to, from),
        due_after: Date.diff(due_on, from),
        days_late: max(Date.diff(to, due_on), 0),
        archived?: archived_between?(archive_periods, from, to)
      }
    end)
  end

  # On the day of a change, the new interval already applies
  defp interval_on(habit, past_intervals, date) do
    past_intervals
    |> Enum.filter(&Date.after?(&1.changed_on, date))
    |> Enum.min_by(& &1.changed_on, Date, fn -> habit end)
  end

  @doc """
  Whether the habit spent any of the time between two days in the archive.
  """
  def archived_between?(archive_periods, from, to) do
    Enum.any?(
      archive_periods,
      &(Date.before?(&1.archived_on, to) and Date.after?(&1.restored_on, from))
    )
  end

  @doc """
  Sums up gaps. `average_days` is `nil` when there are none that count.
  """
  def summarize(gaps) do
    counted = Enum.reject(gaps, & &1.archived?)
    total = length(counted)

    %{
      average_days: if(total > 0, do: Enum.sum_by(counted, & &1.days) / total),
      on_time: Enum.count(counted, &(&1.days_late == 0)),
      total: total
    }
  end
end
