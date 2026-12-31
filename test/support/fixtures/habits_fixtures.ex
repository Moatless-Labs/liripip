defmodule Liripip.HabitsFixtures do
  @moduledoc """
  Test helpers for creating entities via the `Liripip.Habits` context.
  """

  alias Liripip.Habits

  @doc """
  Creates a habit due every 10 days. `days_ago` says when it was last done.
  """
  def habit_fixture(scope, attrs \\ %{}) do
    today = Habits.today(scope)
    {days_ago, attrs} = attrs |> Map.new() |> Map.pop(:days_ago, 0)

    {:ok, habit} =
      Habits.create_habit(
        scope,
        Enum.into(attrs, %{
          name: "Water the plants",
          interval_count: 10,
          interval_unit: :day,
          last_completed_on: Date.add(today, -days_ago)
        })
      )

    Habits.get_habit(scope, habit.id, today)
  end

  def group_fixture(scope, name) do
    {:ok, group} = Habits.create_group(scope, %{name: name})
    group
  end
end
