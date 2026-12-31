defmodule Liripip.Habits.PastInterval do
  @moduledoc """
  An interval that a habit had until the day it was changed.

  The current interval is only on the habit itself. A habit whose interval
  never changed has none of these.
  """
  use Ecto.Schema

  schema "past_intervals" do
    field :interval_count, :integer
    field :interval_unit, Ecto.Enum, values: [:day, :week, :month, :year]
    # The first day on which it didn't apply anymore
    field :changed_on, :date

    belongs_to :habit, Liripip.Habits.Habit

    timestamps(type: :utc_datetime, updated_at: false)
  end
end
