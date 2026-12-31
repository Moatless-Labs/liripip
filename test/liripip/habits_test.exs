defmodule Liripip.HabitsTest do
  use Liripip.DataCase, async: true

  import Liripip.AccountsFixtures
  import Liripip.HabitsFixtures

  alias Liripip.Habits
  alias Liripip.Habits.{ArchivePeriod, Completion, Habit, PastInterval}

  setup do
    scope = user_scope_fixture()
    %{scope: scope, today: Habits.today(scope)}
  end

  defp reload(scope, habit), do: Habits.get_habit(scope, habit.id, Habits.today(scope))

  test "today/1 is the date in the user's timezone" do
    # These two are always 25 hours apart, so never on the same date
    ahead = user_scope_fixture(%{user_fixture() | timezone: "Pacific/Kiritimati"})
    behind = user_scope_fixture(%{user_fixture() | timezone: "Pacific/Pago_Pago"})
    assert Date.after?(Habits.today(ahead), Habits.today(behind))
  end

  describe "list_habits/3" do
    test "puts the largest share of the interval first", %{scope: scope, today: today} do
      habit_fixture(scope, name: "fresh")
      habit_fixture(scope, name: "overdue", days_ago: 12)
      # More days have passed, but it is a smaller share of the interval
      habit_fixture(scope, name: "yearly", days_ago: 40, interval_count: 1, interval_unit: :year)
      habit_fixture(scope, name: "halfway", days_ago: 5)

      assert Enum.map(Habits.list_habits(scope, today), & &1.name) ==
               ~w(overdue halfway yearly fresh)
    end

    test "sorts by due date, name or last done", %{scope: scope, today: today} do
      habit_fixture(scope, name: "banana", days_ago: 3)
      habit_fixture(scope, name: "Cherry", days_ago: 9, interval_count: 30)
      habit_fixture(scope, name: "apple", days_ago: 1, interval_count: 2)
      sorted = fn sort -> Enum.map(Habits.list_habits(scope, today, sort), & &1.name) end

      assert sorted.(:urgency) == ~w(apple banana Cherry)
      assert sorted.(:due_date) == ~w(apple banana Cherry)
      assert sorted.(:name) == ~w(apple banana Cherry)
      assert sorted.(:last_done) == ~w(Cherry banana apple)

      # Overdue for longer, but by a smaller share of its interval
      habit_fixture(scope, name: "Daily", days_ago: 2, interval_count: 1)
      habit_fixture(scope, name: "yearly", days_ago: 372, interval_count: 1, interval_unit: :year)
      assert sorted.(:urgency) |> Enum.take(2) == ~w(Daily yearly)
      assert sorted.(:due_date) |> Enum.take(2) == ~w(yearly Daily)
    end

    test "breaks ties the same way every time", %{scope: scope, today: today} do
      ids = for _ <- 1..5, do: habit_fixture(scope).id

      for sort <- [:urgency, :due_date, :name, :last_done],
          do: assert(Enum.map(Habits.list_habits(scope, today, sort), & &1.id) == ids)

      # The most urgent of several habits with the same name comes first
      urgent = habit_fixture(scope, days_ago: 5)
      assert hd(Habits.list_habits(scope, today, :name)).id == urgent.id
    end

    test "leaves out other people's habits", %{scope: scope, today: today} do
      habit_fixture(user_scope_fixture())
      assert Habits.list_habits(scope, today) == []
    end
  end

  describe "put_sort/2" do
    test "is remembered for that user only, and broadcast", %{scope: scope} do
      Habits.subscribe(scope)
      assert Habits.get_sort(scope) == :urgency
      assert Habits.put_sort(scope, "name") == {:ok, :name}
      assert_receive :habits_changed
      assert Habits.get_sort(scope) == :name
      assert Habits.get_sort(user_scope_fixture()) == :urgency
    end

    test "falls back to urgency", %{scope: scope} do
      for unknown <- ["email", "", nil, %{"a" => "b"}] do
        {:ok, :name} = Habits.put_sort(scope, "name")
        assert Habits.put_sort(scope, unknown) == {:ok, :urgency}
        assert Habits.get_sort(scope) == :urgency
      end
    end
  end

  describe "create_habit/2" do
    test "records the last time as the first completion", %{scope: scope, today: today} do
      habit = habit_fixture(scope, days_ago: 3)
      assert habit.last_completed_on == Date.add(today, -3)
      assert habit.urgency.days_left == 7
    end

    test "defaults to done today", %{scope: scope, today: today} do
      attrs = %{"name" => "Call mom", "interval_count" => "3", "interval_unit" => "month"}
      assert {:ok, habit} = Habits.create_habit(scope, attrs)
      assert reload(scope, habit).last_completed_on == today
    end

    test "rejects bad input", %{scope: scope, today: today} do
      assert {:error, changeset} = Habits.create_habit(scope, %{})
      assert %{name: [_], interval_count: [_], interval_unit: [_]} = errors_on(changeset)

      attrs = %{name: "x", interval_count: 1, interval_unit: :day}
      future = Map.put(attrs, :last_completed_on, Date.add(today, 1))
      assert {:error, changeset} = Habits.create_habit(scope, future)
      assert %{last_completed_on: ["can't be in the future"]} = errors_on(changeset)

      blank = Map.put(attrs, :last_completed_on, "")
      assert {:error, changeset} = Habits.create_habit(scope, blank)
      assert %{last_completed_on: ["can't be blank"]} = errors_on(changeset)
    end
  end

  describe "complete_habit/3" do
    test "restarts the interval without banking time", %{scope: scope, today: today} do
      habit = habit_fixture(scope, days_ago: 4)
      assert {:ok, _} = Habits.complete_habit(scope, habit)
      assert reload(scope, habit).urgency.due_on == Date.add(today, 10)
    end

    test "an older day only adds history", %{scope: scope, today: today} do
      habit = habit_fixture(scope, days_ago: 4)
      older = %{"completed_on" => Date.to_iso8601(Date.add(today, -6))}
      assert {:ok, _} = Habits.complete_habit(scope, habit, older)

      assert reload(scope, habit).last_completed_on == Date.add(today, -4)
      assert Repo.aggregate(Completion, :count) == 2
    end

    test "rejects a repeated or future day", %{scope: scope, today: today} do
      habit = habit_fixture(scope)
      assert {:error, changeset} = Habits.complete_habit(scope, habit)
      assert %{completed_on: ["is already recorded"]} = errors_on(changeset)

      future = %{completed_on: Date.add(today, 1)}
      assert {:error, changeset} = Habits.complete_habit(scope, habit, future)
      assert %{completed_on: ["can't be in the future"]} = errors_on(changeset)
    end

    test "returns an error if the habit was just deleted", %{scope: scope} do
      habit = habit_fixture(scope, days_ago: 1)
      {:ok, _} = Habits.delete_habit(scope, habit)
      assert {:error, :not_found} = Habits.complete_habit(scope, habit)
    end
  end

  describe "list_completions/3" do
    test "gives the newest first and says if there are more", %{scope: scope, today: today} do
      habit = habit_fixture(scope, days_ago: 4)
      habit_fixture(scope, name: "other")
      days = [today, Date.add(today, -4), Date.add(today, -6)]

      for day <- [Date.add(today, -6), today],
          do: {:ok, _} = Habits.complete_habit(scope, habit, %{completed_on: day})

      assert {completions, false} = Habits.list_completions(scope, habit, 3)
      assert Enum.map(completions, & &1.completed_on) == days

      assert {completions, true} = Habits.list_completions(scope, habit, 2)
      assert Enum.map(completions, & &1.completed_on) == Enum.take(days, 2)
    end
  end

  describe "delete_completion/2" do
    test "goes back to the previous completion", %{scope: scope, today: today} do
      habit = habit_fixture(scope, days_ago: 4)
      {:ok, completion} = Habits.complete_habit(scope, habit)
      assert {:ok, %{completed_on: ^today}} = Habits.delete_completion(scope, completion.id)
      assert reload(scope, habit).last_completed_on == Date.add(today, -4)
      assert {:error, :not_found} = Habits.delete_completion(scope, completion.id)
    end

    test "keeps the only completion", %{scope: scope} do
      habit_fixture(scope)

      assert {:error, :only_completion} =
               Habits.delete_completion(scope, Repo.one!(Completion).id)
    end
  end

  test "archived habits keep their days, except when undoing", %{scope: scope} do
    habit = habit_fixture(scope, days_ago: 4)
    {:ok, completion} = Habits.complete_habit(scope, habit)
    {:ok, _} = Habits.archive_habit(scope, habit)

    assert Habits.delete_completion(scope, completion.id) == {:error, :archived}
    assert Repo.reload(completion)
    assert {:ok, _} = Habits.undo_complete_habit(scope, completion)
    refute Repo.reload(completion)
  end

  describe "undo_delete_completion/2" do
    setup %{scope: scope} do
      habit = habit_fixture(scope, days_ago: 4)
      {:ok, completion} = Habits.complete_habit(scope, habit)
      {:ok, completion} = Habits.delete_completion(scope, completion.id)
      %{habit: habit, completion: completion}
    end

    test "puts the day back, once", %{scope: scope, today: today} = context do
      for _ <- 1..2,
          do: assert({:ok, _} = Habits.undo_delete_completion(scope, context.completion))

      assert reload(scope, context.habit).last_completed_on == today
      assert Repo.aggregate(Completion, :count) == 2
    end

    test "also works for an archived habit", %{scope: scope, today: today} = context do
      {:ok, _} = Habits.archive_habit(scope, context.habit)
      assert {:ok, _} = Habits.undo_delete_completion(scope, context.completion)
      assert [%{last_completed_on: ^today}] = Habits.list_archived_habits(scope)
    end

    test "says when the habit is gone or someone else's", %{scope: scope} = context do
      other = user_scope_fixture()
      assert Habits.undo_delete_completion(other, context.completion) == {:error, :not_found}
      {:ok, _} = Habits.delete_habit(scope, context.habit)
      assert Habits.undo_delete_completion(scope, context.completion) == {:error, :not_found}
    end
  end

  describe "changing an interval" do
    defp past_intervals do
      for past <- Repo.all(PastInterval), do: {past.interval_count, past.interval_unit}
    end

    test "remembers the one that applied before that day", %{scope: scope, today: today} do
      habit = habit_fixture(scope)
      {:ok, habit} = Habits.update_habit(scope, habit, %{name: "Renamed", interval_count: 10})
      assert past_intervals() == []

      {:ok, habit} = Habits.update_habit(scope, habit, %{interval_unit: :week})
      assert [%{changed_on: ^today, habit_id: id}] = Repo.all(PastInterval)
      assert id == habit.id

      {:ok, _} = Habits.update_habit(scope, habit, %{interval_count: 3})
      assert past_intervals() == [{10, :day}]
    end

    test "uses the saved interval when the form was opened earlier", %{scope: scope} do
      old_copy = habit_fixture(scope)
      {:ok, _} = Habits.update_habit(scope, old_copy, %{interval_count: 20})
      Repo.update_all(PastInterval, set: [changed_on: ~D[2026-01-01]])
      {:ok, _} = Habits.update_habit(scope, old_copy, %{interval_count: 30})
      assert Enum.sort(past_intervals()) == [{10, :day}, {20, :day}]
    end

    test "stays in order when the timezone changes in between", %{scope: scope} do
      # These two are always 25 hours apart, so never on the same date
      ahead = put_in(scope.user.timezone, "Pacific/Kiritimati")
      behind = put_in(scope.user.timezone, "Pacific/Pago_Pago")
      habit = habit_fixture(scope)

      {:ok, habit} = Habits.update_habit(ahead, habit, %{interval_count: 20})
      {:ok, _} = Habits.update_habit(behind, habit, %{interval_count: 30})
      assert past_intervals() == [{10, :day}]
    end

    test "remembers nothing when it isn't saved", %{scope: scope} do
      habit = habit_fixture(scope)
      group_fixture(scope, "Kitchen")

      for wrong <- [%{name: ""}, %{new_group_name: "kitchen"}] do
        attrs = Map.put(wrong, :interval_count, 5)
        assert {:error, _} = Habits.update_habit(scope, habit, attrs)
      end

      assert past_intervals() == []
    end
  end

  describe "archive_habit/2 and restore_habit/2" do
    test "put a habit away and bring it back with its history", %{scope: scope, today: today} do
      habit = habit_fixture(scope, days_ago: 12)
      {:ok, _} = Habits.complete_habit(scope, habit, %{completed_on: Date.add(today, -4)})
      other = habit_fixture(scope)

      assert {:ok, %{archived_at: %DateTime{}} = archived} = Habits.archive_habit(scope, habit)
      assert Enum.map(Habits.list_habits(scope, today), & &1.id) == [other.id]
      assert [%{last_completed_on: last}] = Habits.list_archived_habits(scope)
      assert last == Date.add(today, -4)
      refute reload(scope, habit)

      assert {:ok, %{archived_at: nil}} = Habits.restore_habit(scope, archived)
      assert Habits.list_archived_habits(scope) == []
      assert reload(scope, habit).urgency.days_left == 6
      assert {[_, _], false} = Habits.list_completions(scope, habit, 5)
    end

    test "an archived habit can't be done, also with an old copy of it", context do
      %{scope: scope, today: today} = context
      habit = habit_fixture(scope, days_ago: 4)
      {:ok, archived} = Habits.archive_habit(scope, habit)

      assert Habits.complete_habit(scope, habit) == {:error, :not_found}
      older = %{completed_on: Date.add(today, -1)}
      assert Habits.complete_habit(scope, archived, older) == {:error, :not_found}

      {:ok, restored} = Habits.restore_habit(scope, archived)
      assert {:ok, _} = Habits.complete_habit(scope, restored)
    end

    test "remember how long the habit was away", %{scope: scope, today: today} do
      habit = habit_fixture(scope, days_ago: 40)
      {:ok, _} = Habits.archive_habit(scope, habit)
      {:ok, _} = Habits.restore_habit(scope, habit)
      assert Repo.all(ArchivePeriod) == []

      since = DateTime.add(DateTime.utc_now(:second), -30, :day)
      {:ok, _} = Habits.archive_habit(scope, habit)
      Repo.update_all(Habit, set: [archived_at: since])
      # Archiving again from another tab doesn't start over
      assert {:ok, %{archived_at: ^since}} = Habits.archive_habit(scope, habit)

      for _ <- 1..2, do: assert({:ok, %{archived_at: nil}} = Habits.restore_habit(scope, habit))
      assert [%{archived_on: archived_on, restored_on: ^today}] = Repo.all(ArchivePeriod)
      assert archived_on == Date.add(today, -30)
    end

    test "undoing leaves no trace, also after midnight", %{scope: scope} do
      habit = habit_fixture(scope)
      {:ok, archived} = Habits.archive_habit(scope, habit)
      yesterday = DateTime.add(DateTime.utc_now(:second), -1, :day)
      Repo.update_all(Habit, set: [archived_at: yesterday])
      assert {:ok, %{archived_at: nil}} = Habits.undo_archive_habit(scope, archived)
      assert Repo.all(ArchivePeriod) == []

      {:ok, _} = Habits.delete_habit(scope, habit)
      assert Habits.undo_archive_habit(scope, archived) == {:error, :not_found}
    end

    test "say when the habit is gone", %{scope: scope} do
      habit = habit_fixture(scope)
      {:ok, _} = Habits.delete_habit(scope, habit)
      assert Habits.archive_habit(scope, habit) == {:error, :not_found}
      assert Habits.restore_habit(scope, habit) == {:error, :not_found}
    end

    test "are broadcast", %{scope: scope} do
      habit = habit_fixture(scope)
      Habits.subscribe(scope)
      {:ok, archived} = Habits.archive_habit(scope, habit)
      assert_receive :habits_changed
      {:ok, _} = Habits.restore_habit(scope, archived)
      assert_receive :habits_changed
    end
  end

  test "update_habit/3 and delete_habit/2", %{scope: scope} do
    habit = habit_fixture(scope)
    assert {:ok, habit} = Habits.update_habit(scope, habit, %{interval_count: 20})
    assert reload(scope, habit).urgency.days_left == 20

    assert {:ok, _} = Habits.delete_habit(scope, habit)
    assert {:ok, _} = Habits.delete_habit(scope, habit)
    assert Repo.aggregate(Completion, :count) == 0
  end

  test "nobody can reach someone else's habits", %{scope: scope, today: today} do
    owner = user_scope_fixture()
    habit = habit_fixture(owner, days_ago: 1)
    {:ok, completion} = Habits.complete_habit(owner, habit)

    refute Habits.get_habit(scope, habit.id, today)
    assert_raise FunctionClauseError, fn -> Habits.update_habit(scope, habit, %{name: "x"}) end
    assert_raise FunctionClauseError, fn -> Habits.change_habit(scope, habit) end
    assert_raise FunctionClauseError, fn -> Habits.delete_habit(scope, habit) end
    assert_raise FunctionClauseError, fn -> Habits.complete_habit(scope, habit) end
    assert_raise FunctionClauseError, fn -> Habits.archive_habit(scope, habit) end
    assert_raise FunctionClauseError, fn -> Habits.restore_habit(scope, habit) end
    assert_raise FunctionClauseError, fn -> Habits.undo_archive_habit(scope, habit) end
    {:ok, _} = Habits.archive_habit(owner, habit)
    assert Habits.list_archived_habits(scope) == []
    assert_raise FunctionClauseError, fn -> Habits.list_completions(scope, habit, 1) end
    assert {:error, :not_found} = Habits.delete_completion(scope, completion.id)

    # Naming another owner in the attributes has no effect
    assert {:ok, %Habit{} = mine} =
             Habits.create_habit(scope, %{
               name: "x",
               interval_count: 1,
               interval_unit: :day,
               user_id: owner.user.id
             })

    assert mine.user_id == scope.user.id
  end

  test "changes are broadcast to that user only", %{scope: scope} do
    Habits.subscribe(scope)
    habit_fixture(user_scope_fixture())
    refute_receive :habits_changed, 50
    habit_fixture(scope)
    assert_receive :habits_changed
  end
end
