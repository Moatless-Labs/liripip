defmodule Liripip.Habits.Statistics do
  @moduledoc """
  How a habit is really going, worked out from its completions.

  A *gap* is the time from one completion to the next. It is judged by the
  interval or schedule that applied on the day of the later one, because that is
  what its tile showed. The first completion ends no gap.

  Gaps that the habit partly spent in the archive don't count, since nobody
  expected it to be done then.
  """

  alias Liripip.Habits.{Schedule, Urgency}

  @doc """
  Returns the gaps between the given days, oldest first.
  """
  def gaps(habit, completed_on, past_intervals, archive_periods) do
    days = Enum.sort(completed_on, Date)

    days
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.map_reduce(nil, fn [from, to], state ->
      timing = timing_on(habit, past_intervals, to)
      {due_on, state} = due_on(timing, from, to, days, state)

      gap = %{
        from: from,
        to: to,
        days: Date.diff(to, from),
        due_after: Date.diff(due_on, from),
        days_late: max(Date.diff(to, due_on), 0),
        archived?: archived_between?(archive_periods, from, to)
      }

      {gap, state}
    end)
    |> elem(0)
  end

  # When it was due after it was done on `from`. Keeps track of what is settled,
  # so that the completions of a schedule are only gone through once.
  defp due_on(%{kind: :schedule} = schedule, from, to, days, state) do
    settled =
      cond do
        # There was no tile yet, so this only looks at the time before
        Date.before?(to, schedule.scheduled_on) ->
          Schedule.settled(schedule, from, [from])

        match?({^schedule, _}, state) ->
          Schedule.settle(schedule, elem(state, 1), from)

        true ->
          earlier = Enum.take_while(days, &Date.before?(&1, to))
          Schedule.settled(schedule, schedule.scheduled_on, earlier)
      end

    known? = not Date.before?(to, schedule.scheduled_on)
    {Schedule.next(schedule, settled), if(known?, do: {schedule, settled})}
  end

  defp due_on(interval, from, _to, _days, _state), do: {Urgency.due_on(interval, from), nil}

  # On the day of a change, the new one already applies
  defp timing_on(habit, past_intervals, date) do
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
