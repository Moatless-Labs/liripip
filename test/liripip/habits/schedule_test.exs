defmodule Liripip.Habits.ScheduleTest do
  use ExUnit.Case, async: true

  alias Liripip.Habits.{Habit, PastInterval, Schedule, Statistics, Urgency}

  @month_end %{schedule: :monthly, on_day: 31}

  # The next dates after the first one
  defp dates(schedule, date, count) do
    schedule
    |> Schedule.next(date)
    |> Stream.iterate(&Schedule.next(schedule, &1))
    |> Enum.take(count)
  end

  test "each week on a day" do
    tuesday = %{schedule: :weekly, on_weekday: 2}
    assert dates(tuesday, ~D[2026-12-29], 2) == [~D[2027-01-05], ~D[2027-01-12]]
    assert dates(tuesday, ~D[2026-12-28], 1) == [~D[2026-12-29]]
  end

  test "each month on a day, or the last one" do
    assert dates(@month_end, ~D[2027-12-31], 4) ==
             [~D[2028-01-31], ~D[2028-02-29], ~D[2028-03-31], ~D[2028-04-30]]

    thirtieth = %{schedule: :monthly, on_day: 30}
    assert dates(thirtieth, ~D[2027-01-30], 2) == [~D[2027-02-28], ~D[2027-03-30]]
  end

  test "each month on a weekday" do
    first_monday = %{schedule: :monthly_weekday, on_week: 1, on_weekday: 1}
    assert dates(first_monday, ~D[2027-01-31], 2) == [~D[2027-02-01], ~D[2027-03-01]]
    fourth_friday = %{schedule: :monthly_weekday, on_week: 4, on_weekday: 5}
    assert dates(fourth_friday, ~D[2027-01-01], 2) == [~D[2027-01-22], ~D[2027-02-26]]
    last_friday = %{schedule: :monthly_weekday, on_week: 5, on_weekday: 5}
    assert dates(last_friday, ~D[2027-01-01], 2) == [~D[2027-01-29], ~D[2027-02-26]]
  end

  test "each year on a date" do
    leap_day = %{schedule: :yearly, on_month: 2, on_day: 29}

    assert dates(leap_day, ~D[2027-01-01], 3) ==
             [~D[2027-02-28], ~D[2028-02-29], ~D[2029-02-28]]
  end

  test "next/2 and latest/2 agree with going through the days" do
    schedules =
      for(d <- 1..7, do: %{schedule: :weekly, on_weekday: d}) ++
        for(d <- [1, 15, 28, 29, 30, 31], do: %{schedule: :monthly, on_day: d}) ++
        for(
          w <- 1..5,
          d <- 1..7,
          do: %{schedule: :monthly_weekday, on_week: w, on_weekday: d}
        ) ++ for(d <- [1, 29], do: %{schedule: :yearly, on_month: 2, on_day: d})

    days = Enum.to_list(Date.range(~D[2027-12-01], ~D[2029-03-31]))

    for schedule <- schedules do
      due = Enum.filter(days, &(Schedule.latest(schedule, &1) == &1))

      for [this, next] <- Enum.chunk_every(due, 2, 1, :discard),
          day <- Date.range(this, Date.add(next, -1)) do
        assert Schedule.latest(schedule, day) == this
        assert Schedule.next(schedule, day) == next
      end

      # One in each period, whatever the calendar looks like
      count = %{weekly: 69..70, yearly: 2..2}
      assert length(due) in Map.get(count, schedule.schedule, 16..16)
    end
  end

  describe "what is settled" do
    defp due_on(days, start \\ ~D[2027-01-10]),
      do: Schedule.next(@month_end, Schedule.settled(@month_end, start, days))

    test "nothing yet" do
      assert due_on([]) == ~D[2027-01-31]
      assert due_on([], ~D[2027-01-31]) == ~D[2027-01-31]
      assert due_on([], ~D[2027-02-01]) == ~D[2027-02-28]
    end

    test "doing it early counts for the coming date, but only for that one" do
      assert due_on([~D[2027-01-28]]) == ~D[2027-02-28]
      assert due_on([~D[2027-01-28], ~D[2027-01-29]]) == ~D[2027-02-28]
      assert due_on([~D[2027-01-31]]) == ~D[2027-02-28]
    end

    test "doing it late doesn't move the next one" do
      assert due_on([~D[2027-01-28], ~D[2027-03-02]]) == ~D[2027-03-31]
      # Paid late for January, and then early for February
      assert due_on([~D[2027-02-03], ~D[2027-02-25]]) == ~D[2027-03-31]
    end

    test "doing it once settles all that were missed" do
      assert due_on([~D[2027-05-03]]) == ~D[2027-05-31]
      assert due_on([~D[2027-04-30]]) == ~D[2027-05-31]
    end

    test "days from before the schedule don't count, so the first date is never skipped" do
      assert due_on([~D[2026-12-30], ~D[2027-01-05], ~D[2027-01-09]]) == ~D[2027-01-31]
      assert due_on([~D[2027-01-10]]) == ~D[2027-02-28]
    end
  end

  test "the color goes from the last time to the due date" do
    urgency = fn days, today ->
      last = Enum.max(days, Date, fn -> nil end)
      habit = struct!(Habit, Map.merge(@month_end, %{kind: :schedule, last_completed_on: last}))
      Urgency.new(%{habit | scheduled_on: ~D[2027-01-11]}, today, days)
    end

    assert %{progress: +0.0, days_since: nil, days_left: 20} = urgency.([], ~D[2027-01-11])
    assert %{progress: 0.5} = urgency.([], ~D[2027-01-21])
    assert %{progress: 1.0, dates_missed: 0} = urgency.([], ~D[2027-01-31])
    assert %{progress: 1.05, dates_missed: 1, days_left: -1} = urgency.([], ~D[2027-02-01])
    assert %{dates_missed: 1} = urgency.([], ~D[2027-02-28])
    assert %{dates_missed: 2, due_on: ~D[2027-01-31]} = urgency.([], ~D[2027-03-01])
    done = [~D[2027-01-31]]
    assert %{progress: +0.0, days_left: 28, days_since: 0} = urgency.(done, ~D[2027-01-31])
    assert %{progress: 1.0} = urgency.(done, ~D[2027-02-28])
  end

  describe "statistics" do
    @habit struct!(Habit, Map.merge(@month_end, %{kind: :schedule, scheduled_on: ~D[2027-01-10]}))

    defp late(days, past \\ []),
      do: for(gap <- Statistics.gaps(@habit, days, past, []), do: gap.days_late)

    test "judge each completion by the date that was due" do
      days = [~D[2027-01-31], ~D[2027-02-25], ~D[2027-04-02], ~D[2027-04-30], ~D[2027-07-01]]
      assert late(days) == [0, 2, 0, 31]
      assert [%{days: 25, due_after: 28}] = Statistics.gaps(@habit, Enum.take(days, 2), [], [])
    end

    test "cope with days from before the habit was added" do
      assert late([~D[2026-10-31], ~D[2026-11-30], ~D[2027-01-02], ~D[2027-01-31]]) == [0, 2, 0]
      # November 3 was late for October, and doesn't count for November as well
      assert late([~D[2026-09-30], ~D[2026-11-03], ~D[2026-12-20]]) == [3, 20]
    end

    test "use what applied on the day" do
      past = %PastInterval{interval_count: 10, interval_unit: :day, changed_on: ~D[2027-01-10]}
      # Two days late for the interval, and then on time for the schedule
      assert late([~D[2026-12-20], ~D[2027-01-01], ~D[2027-01-31]], [past]) == [2, 0]
    end
  end
end
