defmodule Liripip.Habits.HabitTest do
  use Liripip.DataCase, async: true

  alias Liripip.Habits.{Completion, Habit}

  @valid %{name: "Call mom", interval_count: 3, interval_unit: "month"}

  test "accepts every unit" do
    for unit <- ~w(day week month year) do
      assert Habit.changeset(%Habit{}, %{@valid | interval_unit: unit}).valid?
    end
  end

  test "requires a name and a sensible interval" do
    assert %{name: [_], interval_count: [_], interval_unit: [_]} =
             errors_on(Habit.changeset(%Habit{}, %{}))

    for bad <- [
          %{name: "   "},
          %{name: String.duplicate("a", 101)},
          %{interval_count: 0},
          %{interval_count: 1000},
          %{interval_unit: "decade"}
        ] do
      refute Habit.changeset(%Habit{}, Map.merge(@valid, bad)).valid?
    end
  end

  test "a description is optional, and keeps its lines" do
    change = &Habit.changeset(%Habit{description: "Old"}, Map.put(@valid, :description, &1))
    described = &Ecto.Changeset.get_field(change.(&1), :description)

    assert described.(" Ask for Sam.\r\n\r\nNot Kim. \r\n") == "Ask for Sam.\n\nNot Kim."
    for empty <- [nil, "", " \r\n "], do: assert(described.(empty) == nil)

    # Line breaks count once, as people would count them
    assert change.(String.duplicate("a\r\n", 999) <> "aa").valid?

    assert %{description: ["should be at most 2000 character(s)"]} =
             errors_on(change.(String.duplicate("a", 2001)))
  end

  test "an icon is optional, and one of those that exist" do
    change = &Habit.changeset(&1, Map.put(@valid, :icon, &2))
    icon = &Ecto.Changeset.get_field(&1, :icon)

    assert icon.(change.(%Habit{}, "phone")) == "phone"
    for none <- [nil, ""], do: assert(icon.(change.(%Habit{icon: "phone"}, none)) == nil)
    # Saved under the name it has now
    assert icon.(change.(%Habit{}, "help-circle")) == "circle-question-mark"

    for unknown <- ["nope", "<svg>", "../phone", String.duplicate("a", 300)] do
      assert errors_on(change.(%Habit{}, unknown)) == %{icon: ["is not a known icon"]}
    end

    # A later version of the icons may not have it anymore
    assert change.(%Habit{icon: "dropped"}, "dropped").valid?
  end

  test "completions can be today or earlier, but not in the future" do
    today = ~D[2026-03-10]
    changeset = &Completion.changeset(%Completion{}, %{completed_on: &1}, today)

    assert changeset.(today).valid?
    assert changeset.(~D[2025-03-10]).valid?
    assert %{completed_on: ["can't be in the future"]} = errors_on(changeset.(~D[2026-03-11]))
    # Before what the database can store
    assert %{completed_on: ["is invalid"]} = errors_on(changeset.("-9999-01-01"))
  end
end
