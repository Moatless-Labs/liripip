defmodule Liripip.Habits.Habit do
  @moduledoc """
  Something to do again within an interval of the last time it was done.
  """
  use Ecto.Schema
  import Ecto.Changeset

  schema "habits" do
    field :name, :string
    field :interval_count, :integer
    field :interval_unit, Ecto.Enum, values: [:day, :week, :month, :year]
    # The most recent completion, filled in by `Liripip.Habits` queries
    field :last_completed_on, :date, virtual: true

    belongs_to :user, Liripip.Accounts.User
    has_many :completions, Liripip.Habits.Completion

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(habit, attrs) do
    habit
    |> cast(attrs, [:name, :interval_count, :interval_unit])
    |> update_change(:name, &(&1 && String.trim(&1)))
    |> validate_required([:name, :interval_count, :interval_unit])
    |> validate_length(:name, max: 100)
    |> validate_number(:interval_count, greater_than: 0, less_than: 1000)
  end
end
