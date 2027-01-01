defmodule Liripip.Habits.PastInterval do
  @moduledoc """
  An interval or schedule that a habit had until the day it was changed.

  The current one is only on the habit itself. A habit for which it never
  changed has none of these. The fields mean the same as those of the habit.
  """
  use Ecto.Schema

  schema "past_intervals" do
    field :kind, Ecto.Enum, values: [:interval, :schedule], default: :interval
    field :interval_count, :integer
    field :interval_unit, Ecto.Enum, values: [:day, :week, :month, :year]
    field :schedule, Ecto.Enum, values: [:weekly, :monthly, :monthly_weekday, :yearly]
    field :on_weekday, :integer
    field :on_day, :integer
    field :on_week, :integer
    field :on_month, :integer
    field :scheduled_on, :date
    # The first day on which it didn't apply anymore
    field :changed_on, :date

    belongs_to :habit, Liripip.Habits.Habit

    timestamps(type: :utc_datetime, updated_at: false)
  end
end
