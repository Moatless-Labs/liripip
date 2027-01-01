defmodule Liripip.Habits.ScheduledHabitsTest do
  use Liripip.DataCase, async: true

  import Liripip.AccountsFixtures
  import Liripip.HabitsFixtures

  alias Liripip.Habits
  alias Liripip.Habits.{ArchivePeriod, Completion, Habit, PastInterval, Schedule}

  setup do
    scope = user_scope_fixture()
    %{scope: scope, today: Habits.today(scope)}
  end

  defp create(scope, attrs),
    do: Habits.create_habit(scope, Map.merge(%{"name" => "Rent", "kind" => "schedule"}, attrs))

  describe "creating" do
    test "needs the fields of its schedule and ignores others", %{scope: scope, today: today} do
      for {attrs, kept} <- [
            {%{"schedule" => "weekly", "on_weekday" => "2"}, %{on_weekday: 2}},
            {%{"schedule" => "monthly", "on_day" => 31}, %{on_day: 31}},
            {%{"schedule" => "monthly_weekday", "on_week" => 5, "on_weekday" => 1},
             %{on_week: 5, on_weekday: 1}},
            {%{"schedule" => "yearly", "on_month" => 2, "on_day" => 29},
             %{on_month: 2, on_day: 29}}
          ] do
        others = %{"on_weekday" => 3, "on_day" => 3, "on_week" => 3, "on_month" => 3}
        others = Map.merge(others, %{"interval_count" => 3, "interval_unit" => "day"})
        assert {:ok, %{id: id}} = create(scope, Map.merge(others, attrs))
        habit = Habits.get_habit(scope, id, today)
        fields = [:on_weekday, :on_day, :on_week, :on_month]
        assert habit |> Map.take(fields) |> Map.reject(&is_nil(elem(&1, 1))) == kept
        assert %{interval_count: nil, scheduled_on: ^today, last_completed_on: nil} = habit
        assert habit.urgency.due_on == Schedule.next(habit, Date.add(today, -1))

        for field <- Map.keys(kept) do
          assert {:error, changeset} = create(scope, Map.delete(attrs, "#{field}"))
          assert errors_on(changeset) == %{field => ["can't be blank"]}
        end
      end

      assert {:error, changeset} = create(scope, %{})
      assert errors_on(changeset) == %{schedule: ["can't be blank"]}
    end

    test "refuses days that don't exist", %{scope: scope} do
      for {attrs, field} <- [
            {%{"schedule" => "weekly", "on_weekday" => 0}, :on_weekday},
            {%{"schedule" => "weekly", "on_weekday" => 8}, :on_weekday},
            {%{"schedule" => "monthly", "on_day" => 32}, :on_day},
            {%{"schedule" => "monthly_weekday", "on_week" => 6, "on_weekday" => 1}, :on_week},
            {%{"schedule" => "yearly", "on_month" => 13, "on_day" => 1}, :on_month},
            {%{"schedule" => "yearly", "on_month" => 4, "on_day" => 31}, :on_day},
            {%{"schedule" => "yearly", "on_month" => 2, "on_day" => 30}, :on_day},
            {%{"schedule" => "daily"}, :schedule}
          ] do
        assert {:error, changeset} = create(scope, attrs)
        assert [^field] = Map.keys(errors_on(changeset))
      end
    end
  end

  test "can be done, undone and done on the same day only once", %{scope: scope, today: today} do
    habit = scheduled_fixture(scope)
    due_on = habit.urgency.due_on
    {:ok, completion} = Habits.complete_habit(scope, habit)
    assert [%{urgency: %{progress: +0.0} = urgency}] = Habits.list_habits(scope, today)
    assert urgency.due_on == Schedule.next(habit, due_on)
    assert {:error, _} = Habits.complete_habit(scope, habit)

    # There is a due date without any completion, so the only one can go
    assert {:ok, _} = Habits.undo_complete_habit(scope, completion)

    assert [%{last_completed_on: nil, urgency: %{due_on: ^due_on}}] =
             Habits.list_habits(scope, today)
  end

  test "each habit counts its own completions", %{scope: scope, today: today} do
    [a, b] = for _ <- 1..2, do: scheduled_fixture(scope, scheduled_on: Date.add(today, -100))
    {:ok, _} = Habits.complete_habit(scope, a)

    missed =
      for h <- Habits.list_habits(scope, today), into: %{}, do: {h.id, h.urgency.dates_missed}

    assert missed[a.id] == 0
    assert missed[b.id] in 3..4
    assert [%{id: first} | _] = Habits.list_habits(scope, today, :last_done)
    assert first == b.id
  end

  describe "changing" do
    test "from an interval keeps the history", %{scope: scope, today: today} do
      habit = habit_fixture(scope, days_ago: 40)
      attrs = %{kind: "schedule", schedule: "weekly", on_weekday: Date.day_of_week(today)}
      assert {:ok, _} = Habits.update_habit(scope, habit, attrs)

      assert %{kind: :schedule, interval_count: nil, interval_unit: nil} =
               habit = Habits.get_habit(scope, habit.id, today)

      # Not overdue, although the last time was weeks ago
      assert %{due_on: ^today, days_since: 40, dates_missed: 0} = habit.urgency
      assert [%{kind: :interval, interval_count: 10, changed_on: ^today}] = Repo.all(PastInterval)
      assert Repo.aggregate(Completion, :count) == 1
    end

    test "to an interval counts from the last time", %{scope: scope, today: today} do
      habit = scheduled_fixture(scope)
      {:ok, _} = Habits.complete_habit(scope, habit, %{completed_on: Date.add(today, -3)})
      habit = Habits.get_habit(scope, habit.id, today)
      attrs = %{kind: "interval", interval_count: 5, interval_unit: "day"}
      assert {:ok, _} = Habits.update_habit(scope, habit, attrs)
      habit = Habits.get_habit(scope, habit.id, today)
      assert %{schedule: nil, on_day: nil, scheduled_on: nil, urgency: %{days_left: 2}} = habit
      assert [%{kind: :schedule, schedule: :monthly, on_day: 31}] = Repo.all(PastInterval)
    end

    test "to an interval needs a last time if there is none", %{scope: scope, today: today} do
      attrs = %{kind: "interval", interval_count: 5, interval_unit: "day"}
      yesterday = Date.add(today, -1)

      for {extra, last} <- [{%{}, today}, {%{last_completed_on: yesterday}, yesterday}] do
        habit = scheduled_fixture(scope)
        assert {:ok, _} = Habits.update_habit(scope, habit, Map.merge(attrs, extra))
        assert %{last_completed_on: ^last} = Habits.get_habit(scope, habit.id, today)
      end

      future = Map.put(attrs, :last_completed_on, Date.add(today, 1))
      assert {:error, changeset} = Habits.update_habit(scope, scheduled_fixture(scope), future)
      assert errors_on(changeset) == %{last_completed_on: ["can't be in the future"]}
    end

    test "saves what was sent, also if the habit changed in the meantime", context do
      %{scope: scope, today: today} = context
      old = scheduled_fixture(scope, schedule: :weekly, on_weekday: 2)
      {:ok, _} = Habits.complete_habit(scope, old)
      interval = %{kind: "interval", interval_count: 3, interval_unit: "day"}
      {:ok, _} = Habits.update_habit(scope, old, interval)
      weekly = %{kind: "schedule", schedule: "weekly", on_weekday: 2}

      assert {:ok, _} = Habits.update_habit(scope, old, weekly)
      assert %{kind: :schedule, on_weekday: 2} = habit = Habits.get_habit(scope, old.id, today)
      assert %{interval_count: nil, scheduled_on: ^today} = habit

      # The other tab emptied the weekday
      {:ok, _} = Habits.update_habit(scope, old, %{schedule: "monthly", on_day: 31})
      attrs = %{schedule: "monthly_weekday", on_week: 1, on_weekday: 2}
      assert {:ok, %{on_weekday: 2, on_day: nil}} = Habits.update_habit(scope, old, attrs)

      {:ok, _} = Habits.update_habit(scope, old, %{schedule: "monthly", on_day: 31})
      attrs = %{schedule: "monthly_weekday", on_week: 1}
      assert {:error, changeset} = Habits.update_habit(scope, old, attrs)
      assert errors_on(changeset) == %{on_weekday: ["can't be blank"]}

      {:ok, _} = Habits.delete_habit(scope, old)
      assert Habits.update_habit(scope, old, %{name: "Gone"}) == {:error, :not_found}
    end

    test "the schedule starts it again, but other changes don't", %{scope: scope, today: today} do
      start = Date.add(today, -100)
      habit = scheduled_fixture(scope, scheduled_on: start)
      assert {:ok, %{scheduled_on: ^start}} = Habits.update_habit(scope, habit, %{name: "Flat"})
      assert {:ok, %{scheduled_on: ^start}} = Habits.update_habit(scope, habit, %{on_day: 31})
      assert Repo.all(PastInterval) == []
      assert {:ok, %{scheduled_on: ^today}} = Habits.update_habit(scope, habit, %{on_day: 1})

      assert %{dates_missed: 0, days_left: left} =
               Habits.get_habit(scope, habit.id, today).urgency

      assert left >= 0
      assert [%{on_day: 31, scheduled_on: ^start}] = Repo.all(PastInterval)
    end
  end

  test "can be archived and restored without ever being done", %{scope: scope, today: today} do
    habit = scheduled_fixture(scope)
    {:ok, _} = Habits.archive_habit(scope, habit)
    assert [%{urgency: %{}}] = Habits.list_archived_habits(scope)
    Repo.update_all(Habit, set: [archived_at: ~U[2026-01-01 12:00:00Z]])
    assert {:ok, _} = Habits.restore_habit(scope, habit)
    assert [%{restored_on: ^today}] = Repo.all(ArchivePeriod)
    assert [_] = Habits.list_habits(scope, today)
  end

  test "has statistics once it was done", %{scope: scope, today: today} do
    weekday = Date.day_of_week(today)
    attrs = [schedule: :weekly, on_weekday: weekday, scheduled_on: Date.add(today, -28)]
    habit = scheduled_fixture(scope, attrs)
    assert Habits.get_statistics(scope, habit.id, today) == nil
    assert Habits.list_neglected_habits(scope, today) == []

    for days_ago <- [28, 20, 12],
        do:
          {:ok, _} =
            Habits.complete_habit(scope, habit, %{completed_on: Date.add(today, -days_ago)})

    statistics = Habits.get_statistics(scope, habit.id, today)
    assert %{on_time: 0, total: 2} = statistics.summary
    assert %{dates_missed: 1, days_left: -7} = statistics.habit.urgency
    # Being overdue now counts as the third time
    assert [%{late: 3, total: 3}] = Habits.list_neglected_habits(scope, today)
  end
end
