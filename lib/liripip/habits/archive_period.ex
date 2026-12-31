defmodule Liripip.Habits.ArchivePeriod do
  @moduledoc """
  A time that a habit spent in the archive, stored when it is restored.

  While it is still there, `archived_at` on the habit says since when.
  """
  use Ecto.Schema

  schema "archive_periods" do
    field :archived_on, :date
    field :restored_on, :date

    belongs_to :habit, Liripip.Habits.Habit

    timestamps(type: :utc_datetime, updated_at: false)
  end
end
