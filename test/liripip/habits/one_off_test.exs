defmodule Liripip.Habits.OneOffTest do
  use Liripip.DataCase, async: true

  import Liripip.AccountsFixtures
  import Liripip.HabitsFixtures

  alias Liripip.Habits
  alias Liripip.Habits.{Completion, Habit, Urgency}

  setup do
    scope = user_scope_fixture()
    %{scope: scope, today: Habits.today(scope)}
  end

  defp names(habits), do: Enum.map(habits, & &1.name)

  describe "creating" do
    test "needs a due date, but no interval or last time", %{scope: scope, today: today} do
      due_on = Date.add(today, 90)

      assert {:ok, %{id: id}} =
               Habits.create_habit(scope, %{kind: "once", name: "Roll over", due_on: due_on})

      assert %{kind: :once, added_on: ^today, due_on: ^due_on, interval_count: nil} =
               habit = Habits.get_habit(scope, id, today)

      assert habit.last_completed_on == nil
      assert %{due_on: ^due_on, days_left: 90, days_since: nil, progress: +0.0} = habit.urgency

      assert {:error, changeset} = Habits.create_habit(scope, %{kind: "once", name: "Roll over"})
      assert errors_on(changeset) == %{due_on: ["can't be blank"]}
    end

    test "refuses days that make no sense", %{scope: scope, today: today} do
      for {due_on, message} <- [
            {Date.add(today, -1), "can't be in the past"},
            {"soon", "is invalid"},
            {%{"year" => "10000", "month" => "1", "day" => "1"}, "is invalid"}
          ] do
        assert {:error, changeset} =
                 Habits.create_habit(scope, %{"kind" => "once", "name" => "A", "due_on" => due_on})

        assert errors_on(changeset) == %{due_on: [message]}
      end
    end

    test "repeats unless told otherwise, and refuses other kinds", %{scope: scope} do
      assert %{kind: :interval, due_on: nil, added_on: nil} = habit_fixture(scope)

      for {kind, message} <- [{"twice", "is invalid"}, {nil, "can't be blank"}] do
        attrs = %{kind: kind, name: "A", interval_count: 1, interval_unit: "day"}
        assert {:error, changeset} = Habits.create_habit(scope, attrs)
        assert errors_on(changeset) == %{kind: [message]}
      end
    end
  end

  describe "changing" do
    test "moves the due date, but not before the day it was added", %{scope: scope, today: today} do
      habit = one_off_fixture(scope, added_ago: 5, due_in: -2)
      yesterday = Date.add(today, -1)
      assert {:ok, _} = Habits.update_habit(scope, habit, %{name: "Still late"})

      assert {:ok, %{due_on: ^yesterday}} =
               Habits.update_habit(scope, habit, %{due_on: yesterday})

      assert {:error, changeset} =
               Habits.update_habit(scope, habit, %{due_on: Date.add(today, -6)})

      assert errors_on(changeset) == %{due_on: ["can't be before the day it was added"]}
    end

    test "never changes the kind", %{scope: scope, today: today} do
      for {habit, attrs} <- [
            {one_off_fixture(scope),
             %{kind: "interval", interval_count: 3, interval_unit: "day"}},
            {habit_fixture(scope), %{kind: "once", due_on: today}}
          ] do
        assert {:error, changeset} = Habits.update_habit(scope, habit, attrs)
        assert errors_on(changeset) == %{kind: ["can't be changed to or from once"]}
        assert {:ok, _} = Habits.update_habit(scope, habit, %{kind: habit.kind, name: "Same"})
      end
    end
  end

  test "the color counts from the day it was added" do
    progress = fn added_on, due_on, today ->
      Urgency.new(%Habit{kind: :once, added_on: added_on, due_on: due_on}, today).progress
    end

    assert progress.(~D[2027-01-01], ~D[2027-01-11], ~D[2027-01-01]) == 0.0
    assert progress.(~D[2027-01-01], ~D[2027-01-11], ~D[2027-01-06]) == 0.5
    assert progress.(~D[2027-01-01], ~D[2027-01-11], ~D[2027-01-11]) == 1.0
    assert progress.(~D[2027-01-01], ~D[2027-01-11], ~D[2027-01-16]) == 1.5
    # Due on the day it was added
    assert progress.(~D[2027-01-01], ~D[2027-01-01], ~D[2027-01-01]) == 1.0
    assert progress.(~D[2027-01-01], ~D[2027-01-01], ~D[2027-01-02]) == 2.0
    # Seen from an earlier timezone
    assert progress.(~D[2027-01-01], ~D[2027-01-11], ~D[2026-12-31]) == 0.0
  end

  test "is sorted among the habits", %{scope: scope, today: today} do
    habit_fixture(scope, name: "Half", days_ago: 5)
    habit_fixture(scope, name: "Done", days_ago: 0)
    one_off_fixture(scope, name: "Once", added_ago: 8, due_in: 2)

    for {sort, order} <- [
          urgency: ~w(Once Half Done),
          due_date: ~w(Once Half Done),
          name: ~w(Done Half Once),
          last_done: ~w(Once Half Done)
        ],
        do: assert(scope |> Habits.list_habits(today, sort) |> names() == order)
  end

  describe "when done" do
    test "it moves to the finished ones, and back when reopened", %{scope: scope, today: today} do
      first = one_off_fixture(scope, name: "First")
      second = one_off_fixture(scope, name: "Second", added_ago: 3, due_in: -1)
      refute Habits.any_done?(scope)

      {:ok, _} = Habits.complete_habit(scope, first)
      {:ok, _} = Habits.complete_habit(scope, second, %{completed_on: Date.add(today, -2)})

      assert Habits.list_habits(scope, today) == []
      assert Habits.get_habit(scope, first.id, today) == nil
      assert Habits.any_done?(scope)
      assert [%{name: "First"}, %{name: "Second"} = done] = Habits.list_done_habits(scope)
      assert %{progress: +0.0, days_since: 2} = done.urgency
      assert Habits.list_done_habits(user_scope_fixture()) == []

      assert {:ok, _} = Habits.reopen_habit(scope, done)
      assert scope |> Habits.list_habits(today) |> names() == ["Second"]
      assert scope |> Habits.list_done_habits() |> names() == ["First"]
      assert Habits.reopen_habit(scope, done) == {:error, :not_found}
    end

    test "it can be undone", %{scope: scope, today: today} do
      {:ok, completion} = Habits.complete_habit(scope, one_off_fixture(scope))
      assert {:ok, _} = Habits.undo_complete_habit(scope, completion)
      assert [_] = Habits.list_habits(scope, today)
    end

    test "it can't be done again on another day", %{scope: scope, today: today} do
      habit = one_off_fixture(scope)
      {:ok, _} = Habits.complete_habit(scope, habit)

      assert {:error, changeset} = Habits.complete_habit(scope, habit)
      assert Habits.already_recorded?(changeset)

      yesterday = %{completed_on: Date.add(today, -1)}
      assert Habits.complete_habit(scope, habit, yesterday) == {:error, :already_done}
      assert Repo.aggregate(Completion, :count) == 1
    end
  end

  test "can be archived and restored, done or not", %{scope: scope, today: today} do
    open = one_off_fixture(scope, name: "Open")
    done = one_off_fixture(scope, name: "Done")
    {:ok, _} = Habits.complete_habit(scope, done)
    for habit <- [open, done], do: {:ok, _} = Habits.archive_habit(scope, habit)

    assert Habits.list_done_habits(scope) == []
    assert scope |> Habits.list_archived_habits() |> names() |> Enum.sort() == ["Done", "Open"]
    assert Habits.reopen_habit(scope, done) == {:error, :archived}

    # On a later day, when the time in the archive of a repeating habit is kept
    Repo.update_all(Habit, set: [archived_at: ~U[2026-01-01 12:00:00Z]])
    for habit <- [open, done], do: assert({:ok, _} = Habits.restore_habit(scope, habit))
    assert scope |> Habits.list_habits(today) |> names() == ["Open"]
    assert scope |> Habits.list_done_habits() |> names() == ["Done"]
  end

  test "stays out of the statistics", %{scope: scope, today: today} do
    habit = one_off_fixture(scope, added_ago: 9, due_in: -5)
    assert Habits.list_neglected_habits(scope, today) == []
    {:ok, _} = Habits.complete_habit(scope, habit)

    refute Habits.any_repeating?(scope)
    assert Habits.get_statistics(scope, habit.id, today) == nil
    assert scope |> Habits.count_completions_by_month(today) |> Enum.all?(&(elem(&1, 1) == 0))

    habit_fixture(scope)
    assert Habits.any_repeating?(scope)
  end

  test "counts in its group until it is done", %{scope: scope} do
    group = group_fixture(scope, "Papers")
    habit = one_off_fixture(scope, group_id: group.id)
    assert [%{habit_count: 1, archived_count: 0}] = Habits.list_groups(scope)
    {:ok, _} = Habits.complete_habit(scope, habit)
    assert [%{habit_count: 0, archived_count: 0}] = Habits.list_groups(scope)
    {:ok, _} = Habits.archive_habit(scope, habit)
    assert [%{habit_count: 1, archived_count: 1}] = Habits.list_groups(scope)
  end
end
