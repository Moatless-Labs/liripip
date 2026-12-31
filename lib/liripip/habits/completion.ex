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
    |> validate_day(:completed_on, today)
    |> unique_constraint(:completed_on,
      name: :completions_habit_id_completed_on_index,
      message: "is already recorded"
    )
  end

  @doc """
  Checks a day on which something was done.
  """
  def validate_day(changeset, field, today) do
    validate_change(changeset, field, fn ^field, date ->
      cond do
        Date.after?(date, today) -> [{field, "can't be in the future"}]
        # The database can't store all of these
        date.year < 1 -> [{field, "is invalid"}]
        true -> []
      end
    end)
  end
end
