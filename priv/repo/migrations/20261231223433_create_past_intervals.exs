defmodule Liripip.Repo.Migrations.CreatePastIntervals do
  use Ecto.Migration

  def change do
    create table(:past_intervals) do
      add :habit_id, references(:habits, on_delete: :delete_all), null: false
      add :interval_count, :integer, null: false
      add :interval_unit, :string, null: false
      add :changed_on, :date, null: false

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create unique_index(:past_intervals, [:habit_id, :changed_on])
  end
end
