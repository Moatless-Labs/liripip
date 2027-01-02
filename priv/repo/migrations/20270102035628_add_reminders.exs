defmodule Liripip.Repo.Migrations.AddReminders do
  use Ecto.Migration

  def change do
    create table(:reminders) do
      add :user_id, references(:users, on_delete: :delete_all), null: false
      add :enabled, :boolean, null: false, default: false
      add :hour, :integer, null: false
      add :next_at, :utc_datetime
      add :last_day, :date
      add :failures, :integer, null: false, default: 0

      timestamps(type: :utc_datetime)
    end

    create unique_index(:reminders, [:user_id])
    # For finding the few that are due without reading the rest
    create index(:reminders, [:next_at])
    create constraint(:reminders, :hour_of_day, check: "hour BETWEEN 0 AND 23")
    create constraint(:reminders, :next_at_if_enabled, check: "enabled = (next_at IS NOT NULL)")
  end
end
