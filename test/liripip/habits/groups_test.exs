defmodule Liripip.Habits.GroupsTest do
  use Liripip.DataCase, async: true

  import Liripip.AccountsFixtures
  import Liripip.HabitsFixtures

  alias Liripip.Habits
  alias Liripip.Habits.{Group, Habit}

  setup do
    scope = user_scope_fixture()
    %{scope: scope, today: Habits.today(scope)}
  end

  defp names(scope), do: Enum.map(Habits.list_groups(scope), & &1.name)

  describe "create_group/2 and rename_group/3" do
    test "need a name that is unique per person, ignoring case", %{scope: scope} do
      kitchen = group_fixture(scope, " Kitchen ")
      assert kitchen.name == "Kitchen"
      health = group_fixture(scope, "Health")
      taken = %{name: ["You already have a group with this name."]}

      assert {:error, changeset} = Habits.create_group(scope, %{name: "kitchen"})
      assert errors_on(changeset) == taken
      assert {:error, changeset} = Habits.rename_group(scope, health, %{name: "KITCHEN"})
      assert errors_on(changeset) == taken

      for name <- ["", "  ", String.duplicate("x", 51)] do
        assert {:error, %{errors: [name: _]}} = Habits.create_group(scope, %{name: name})
        assert {:error, %{errors: [name: _]}} = Habits.rename_group(scope, health, %{name: name})
      end

      assert {:ok, _} = Habits.rename_group(scope, kitchen, %{name: "KITCHEN"})
      assert group_fixture(user_scope_fixture(), "Kitchen")
      assert names(scope) == ~w(KITCHEN Health)
    end

    test "renaming a deleted group is an error", %{scope: scope} do
      group = group_fixture(scope, "Kitchen")
      {:ok, _} = Habits.delete_group(scope, group)
      assert {:error, changeset} = Habits.rename_group(scope, group, %{name: "Bath"})
      assert errors_on(changeset) == %{name: ["This group was deleted."]}
    end
  end

  test "move_group/3 stops at both ends", %{scope: scope} do
    [a, _b, c] = for name <- ~w(A B C), do: group_fixture(scope, name)
    assert Habits.move_group(scope, c, :up) == {:ok, 2}
    assert names(scope) == ~w(A C B)
    assert Habits.move_group(scope, a, :up) == {:ok, 1}
    assert Habits.move_group(scope, a, :down) == {:ok, 2}
    assert Habits.move_group(scope, a, :down) == {:ok, 3}
    assert Habits.move_group(scope, a, :down) == {:ok, 3}
    assert names(scope) == ~w(C B A)
    group_fixture(scope, "D")
    assert names(scope) == ~w(C B A D)

    {:ok, _} = Habits.delete_group(scope, a)
    assert Habits.move_group(scope, a, :up) == {:error, :not_found}
  end

  test "deleting a group keeps its habits, also archived ones", %{scope: scope} do
    group = group_fixture(scope, "Kitchen")
    active = habit_fixture(scope, group_id: group.id)
    archived = habit_fixture(scope, group_id: group.id)
    {:ok, archived} = Habits.archive_habit(scope, archived)
    assert archived.group_id == group.id
    assert [%{habit_count: 2, archived_count: 1}] = Habits.list_groups(scope)

    {:ok, _} = Habits.delete_group(scope, group)
    assert {:ok, _} = Habits.delete_group(scope, group)
    assert Repo.reload(active).group_id == nil
    assert {:ok, %{group_id: nil}} = Habits.restore_habit(scope, archived)
  end

  describe "the group of a habit" do
    test "is optional and can be changed", %{scope: scope} do
      kitchen = group_fixture(scope, "Kitchen")
      habit = habit_fixture(scope)
      assert habit.group_id == nil
      assert {:ok, habit} = Habits.update_habit(scope, habit, %{group_id: kitchen.id})
      assert habit.group_id == kitchen.id
      assert {:ok, %{group_id: nil}} = Habits.update_habit(scope, habit, %{group_id: ""})
    end

    test "can be created along with it", %{scope: scope} do
      habit = habit_fixture(scope, new_group_name: "Kitchen")
      assert [%{id: id, habit_count: 1}] = Habits.list_groups(scope)
      assert habit.group_id == id
      assert {:ok, _} = Habits.update_habit(scope, habit, %{new_group_name: "Health"})
      assert names(scope) == ~w(Kitchen Health)
      assert [%{habit_count: 0}, %{habit_count: 1}] = Habits.list_groups(scope)
    end

    test "isn't created if anything is wrong", %{scope: scope} do
      group_fixture(scope, "Kitchen")
      habit = habit_fixture(scope)

      assert {:error, changeset} = Habits.update_habit(scope, habit, %{new_group_name: "kitchen"})
      assert errors_on(changeset).new_group_name == ["You already have a group with this name."]
      assert {:error, changeset} = Habits.update_habit(scope, habit, %{new_group_name: ""})
      assert errors_on(changeset).new_group_name == ["can't be blank"]

      assert {:error, _} = Habits.update_habit(scope, habit, %{new_group_name: "New", name: ""})
      assert names(scope) == ~w(Kitchen)
    end

    test "can't be deleted or someone else's", %{scope: scope} do
      theirs = group_fixture(user_scope_fixture(), "Kitchen")
      deleted = group_fixture(scope, "Kitchen")
      {:ok, _} = Habits.delete_group(scope, deleted)
      habit = habit_fixture(scope)

      for id <- [theirs.id, deleted.id, 2 ** 63, -(2 ** 64)] do
        assert {:error, changeset} = Habits.update_habit(scope, habit, %{group_id: id})
        assert errors_on(changeset).group_id == ["This group was deleted."]

        attrs = %{name: "x", interval_count: 1, interval_unit: :day, group_id: id}
        assert {:error, %{errors: [group_id: _]}} = Habits.create_habit(scope, attrs)
      end
    end
  end

  test "divide_by_group/2 leaves out empty groups and loses no habits", context do
    %{scope: scope, today: today} = context
    kitchen = group_fixture(scope, "Kitchen")
    group_fixture(scope, "Empty")
    habit_fixture(scope, name: "loose")
    habit_fixture(scope, name: "fresh", group_id: kitchen.id)
    habit_fixture(scope, name: "late", group_id: kitchen.id, days_ago: 11)
    habits = Habits.list_habits(scope, today)

    divide = fn groups ->
      for {group, habits} <- Habits.divide_by_group(habits, groups),
          do: {group && group.name, Enum.map(habits, & &1.name)}
    end

    assert divide.(Habits.list_groups(scope)) ==
             [{"Kitchen", ~w(late fresh)}, {nil, ~w(loose)}]

    assert [{nil, [_, _, _]}] = divide.([])
    assert Habits.divide_by_group([], Habits.list_groups(scope)) == []
  end

  test "other people's groups are out of reach", %{scope: scope} do
    theirs = group_fixture(user_scope_fixture(), "Kitchen")
    assert Habits.list_groups(scope) == []

    for change <- [
          &Habits.rename_group(scope, &1, %{name: "Mine"}),
          &Habits.move_group(scope, &1, :up),
          &Habits.delete_group(scope, &1)
        ],
        do: assert_raise(FunctionClauseError, fn -> change.(theirs) end)

    assert Repo.reload(theirs).name == "Kitchen"
  end

  test "changes are broadcast, and an account can be deleted with everything", %{scope: scope} do
    Habits.subscribe(scope)
    group = group_fixture(scope, "Kitchen")
    assert_receive :habits_changed
    {:ok, _} = Habits.move_group(scope, group, :up)
    assert_receive :habits_changed
    habit_fixture(scope, group_id: group.id)

    Repo.delete!(scope.user)
    refute Repo.reload(group)
    assert Repo.aggregate(from(h in Habit, where: h.group_id == ^group.id), :count) == 0
    assert Repo.aggregate(from(g in Group, where: g.id == ^group.id), :count) == 0
  end
end
