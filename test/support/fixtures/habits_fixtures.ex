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

  @doc """
  Creates something to do once. `due_in` and `added_ago` are days from today.
  """
  def one_off_fixture(scope, attrs \\ %{}) do
    today = Habits.today(scope)
    {days, attrs} = attrs |> Map.new() |> Map.split([:due_in, :added_ago])
    {:ok, habit} = Habits.create_habit(scope, one_off_attrs(today, attrs))

    habit
    |> Ecto.Changeset.change(
      added_on: Date.add(today, -Map.get(days, :added_ago, 0)),
      due_on: Date.add(today, Map.get(days, :due_in, 10))
    )
    |> Liripip.Repo.update!()

    Habits.get_habit(scope, habit.id, today)
  end

  defp one_off_attrs(today, attrs),
    do: Enum.into(attrs, %{kind: :once, name: "Renew the passport", due_on: today})

  @doc """
  Creates a habit that is due each month on its last day, or on another schedule.
  `scheduled_on` is when that was chosen.
  """
  def scheduled_fixture(scope, attrs \\ %{}) do
    {start, attrs} = attrs |> Map.new() |> Map.pop(:scheduled_on, Habits.today(scope))

    defaults = %{kind: :schedule, name: "Pay rent", schedule: :monthly, on_day: 31}
    {:ok, habit} = Habits.create_habit(scope, Enum.into(attrs, defaults))
    habit |> Ecto.Changeset.change(scheduled_on: start) |> Liripip.Repo.update!()
    Habits.get_habit(scope, habit.id, Habits.today(scope))
  end

  def group_fixture(scope, name) do
    {:ok, group} = Habits.create_group(scope, %{name: name})
    group
  end
end
