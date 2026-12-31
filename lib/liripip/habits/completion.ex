defmodule Liripip.Habits.Completion do
  @moduledoc """
  A day on which a habit was done.
  """
  use Ecto.Schema
  import Ecto.Changeset

  schema "completions" do
    field :completed_on, :date

    belongs_to :habit, Liripip.Habits.Habit

    timestamps(type: :utc_datetime, updated_at: false)
  end

  @doc """
  `today` is the current date where the user is, which the server can't assume.
  """
  def changeset(completion, attrs, today) do
    completion
    |> cast(attrs, [:completed_on])
    |> validate_required([:completed_on])
    |> validate_change(:completed_on, fn :completed_on, date ->
      if Date.after?(date, today), do: [completed_on: "can't be in the future"], else: []
    end)
    |> unique_constraint(:completed_on,
      name: :completions_habit_id_completed_on_index,
      message: "is already recorded"
    )
  end
end
