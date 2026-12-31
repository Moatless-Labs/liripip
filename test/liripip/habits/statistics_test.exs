defmodule Liripip.Habits.StatisticsTest do
  use Liripip.DataCase, async: true

  import Liripip.AccountsFixtures
  import Liripip.HabitsFixtures

  alias Liripip.Habits
  alias Liripip.Habits.{ArchivePeriod, Habit, PastInterval, Statistics}

  @habit %Habit{interval_count: 1, interval_unit: :month}

  defp gaps(days, intervals \\ [], periods \\ []),
    do: Statistics.gaps(@habit, days, intervals, periods)

  describe "gaps/4" do
    test "compares each completion with the one before it" do
      assert [first, second] = gaps([~D[2026-03-05], ~D[2026-01-31], ~D[2026-02-28]])

      # Due on the last day of February, so that is on time
      assert %{from: ~D[2026-01-31], to: ~D[2026-02-28], days: 28, days_late: 0} = first
      assert %{days: 5, due_after: 28, days_late: 0, archived?: false} = second
      assert [%{days_late: 1}] = gaps([~D[2026-01-31], ~D[2026-03-01]])
      assert gaps([~D[2026-01-31]]) == []
    end

    test "uses the interval that applied on the day of the completion" do
      past = [
        %PastInterval{interval_count: 10, interval_unit: :day, changed_on: ~D[2026-03-01]},
        %PastInterval{interval_count: 5, interval_unit: :day, changed_on: ~D[2026-02-01]}
      ]

      days = [~D[2026-01-11], ~D[2026-01-31], ~D[2026-02-20], ~D[2026-03-01], ~D[2026-03-31]]
      assert Enum.map(gaps(days, past), & &1.due_after) == [5, 10, 28, 31]
    end

    test "marks those that were partly in the archive" do
      archived? = fn from, to ->
        period = %ArchivePeriod{archived_on: from, restored_on: to}
        [%{archived?: archived?}] = gaps([~D[2026-02-01], ~D[2026-03-01]], [], [period])
        archived?
      end

      assert archived?.(~D[2026-02-10], ~D[2026-02-12])
      assert archived?.(~D[2026-01-01], ~D[2026-02-02])
      assert archived?.(~D[2026-02-28], ~D[2026-05-01])
      # Archived after it was done that day, or restored before that
      refute archived?.(~D[2026-03-01], ~D[2026-05-01])
      refute archived?.(~D[2026-01-01], ~D[2026-02-01])
    end
  end

  test "summarize/1 leaves out archived gaps" do
    period = %ArchivePeriod{archived_on: ~D[2026-03-10], restored_on: ~D[2026-08-01]}
    days = [~D[2026-01-01], ~D[2026-01-21], ~D[2026-03-02], ~D[2026-08-03]]

    assert days |> gaps([], [period]) |> Statistics.summarize() ==
             %{average_days: 30.0, on_time: 1, total: 2}

    assert Statistics.summarize([]) == %{average_days: nil, on_time: 0, total: 0}
  end

  describe "in the database" do
    setup do
      scope = user_scope_fixture()
      %{scope: scope, today: Habits.today(scope)}
    end

    # Done on each of these days, counted back from today
    defp habit_done(scope, name, [first | rest]) do
      habit = habit_fixture(scope, name: name, days_ago: first)

      for days_ago <- rest do
        day = Date.add(Habits.today(scope), -days_ago)
        {:ok, _} = Habits.complete_habit(scope, habit, %{completed_on: day})
      end

      habit
    end

    test "get_statistics/3 has the latest gap first", %{scope: scope, today: today} do
      habit = habit_done(scope, "Oven", [50, 40, 15])
      habit_done(scope, "Other", [3, 2])
      statistics = Habits.get_statistics(scope, habit.id, today)
      assert Enum.map(statistics.gaps, & &1.days) == [25, 10]
      assert statistics.summary == %{average_days: 17.5, on_time: 1, total: 2}
      assert statistics.first_completed_on == Date.add(today, -50)
      assert statistics.habit.urgency.days_left == -5

      {:ok, _} = Habits.archive_habit(scope, habit)
      assert %{habit: %{archived_at: %DateTime{}}} = Habits.get_statistics(scope, habit.id, today)
      refute Habits.get_statistics(user_scope_fixture(), habit.id, today)
    end

    test "get_statistics/3 copes with a habit that is being deleted", context do
      %{scope: scope, today: today} = context
      habit = habit_fixture(scope)
      # What it sees when the habit goes away between its two queries
      Repo.delete_all(Habits.Completion)
      refute Habits.get_statistics(scope, habit.id, today)
    end

    test "changing an interval doesn't rewrite the past", %{scope: scope, today: today} do
      habit = habit_done(scope, "Oven", [50, 20])
      {:ok, _} = Habits.update_habit(scope, habit, %{interval_count: 40})
      assert Habits.get_statistics(scope, habit.id, today).summary.on_time == 0
      {:ok, _} = Habits.complete_habit(scope, habit)
      assert Habits.get_statistics(scope, habit.id, today).summary.on_time == 1
    end

    test "moving to another timezone doesn't archive a finished gap", %{scope: scope} do
      habit = habit_fixture(scope, last_completed_on: ~D[2026-01-01])
      {:ok, _} = Habits.complete_habit(scope, habit, %{completed_on: ~D[2026-01-10]})
      {:ok, _} = Habits.archive_habit(scope, habit)
      # The morning of January 10 in Tokyo, but still January 9 in Los Angeles
      Repo.update_all(Habit, set: [archived_at: ~U[2026-01-09 23:00:00Z]])
      {:ok, _} = Habits.restore_habit(in_timezone(scope, "America/Los_Angeles"), habit)

      assert [%{archived_on: ~D[2026-01-10]}] = Repo.all(ArchivePeriod)
      {:ok, _} = Habits.complete_habit(scope, habit)
      statistics = Habits.get_statistics(scope, habit.id, Habits.today(scope))
      assert [%{archived?: true}, %{archived?: false}] = statistics.gaps
    end

    defp in_timezone(scope, timezone), do: put_in(scope.user.timezone, timezone)

    test "count_completions_by_month/2 covers a year", %{scope: scope} do
      today = ~D[2026-12-31]
      assert Habits.count_completions_by_month(scope, today) |> Enum.all?(&(elem(&1, 1) == 0))
      habit = habit_fixture(scope, last_completed_on: ~D[2025-12-31])

      for day <- [~D[2026-01-01], ~D[2026-02-01], ~D[2026-02-28]],
          do: {:ok, _} = Habits.complete_habit(scope, habit, %{completed_on: day})

      {:ok, _} = Habits.archive_habit(scope, habit)
      habit_fixture(user_scope_fixture(), last_completed_on: ~D[2026-02-01])

      assert [{~D[2026-01-01], 1}, {~D[2026-02-01], 2}, {~D[2026-03-01], 0} | rest] =
               Habits.count_completions_by_month(scope, today)

      assert {~D[2026-12-01], 0} = List.last(rest)
      assert length(rest) == 9
    end

    test "list_neglected_habits/2 puts the largest share of late ones first", context do
      %{scope: scope, today: today} = context
      habit_done(scope, "sometimes", [60, 40, 30, 20, 10])
      habit_done(scope, "always", [60, 40, 20, 0])
      # The third one is late right now
      habit_done(scope, "overdue", [70, 40, 20])
      habit_done(scope, "never", [30, 20, 10, 0])
      habit_done(scope, "too new", [40, 11])
      away = habit_done(scope, "away", [70, 40, 20])
      gone = habit_done(scope, "gone", [60, 40, 20, 0])
      {:ok, _} = Habits.archive_habit(scope, gone)
      habit_done(user_scope_fixture(), "not mine", [60, 40, 20, 0])

      Repo.insert!(%ArchivePeriod{
        habit_id: away.id,
        archived_on: Date.add(today, -15),
        restored_on: today
      })

      assert for(
               n <- Habits.list_neglected_habits(scope, today),
               do: {n.habit.name, n.late, n.total}
             ) ==
               [{"overdue", 3, 3}, {"always", 3, 3}, {"sometimes", 1, 4}]
    end

    test "list_neglected_habits/2 stops at five", %{scope: scope, today: today} do
      for n <- 1..6, do: habit_done(scope, "habit #{n}", [60, 40, 20, 0])
      assert length(Habits.list_neglected_habits(scope, today)) == 5
    end
  end
end
