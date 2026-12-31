defmodule Liripip.Repo.Migrations.AddArchivedAtToHabits do
  use Ecto.Migration

  def change do
    alter table(:habits) do
      add :archived_at, :utc_datetime
    end
  end
end
