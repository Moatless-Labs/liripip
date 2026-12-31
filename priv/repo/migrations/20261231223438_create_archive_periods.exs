defmodule Liripip.Repo.Migrations.CreateArchivePeriods do
  use Ecto.Migration

  def change do
    create table(:archive_periods) do
      add :habit_id, references(:habits, on_delete: :delete_all), null: false
      add :archived_on, :date, null: false
      add :restored_on, :date, null: false

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create index(:archive_periods, [:habit_id])
  end
end
