defmodule Liripip.Repo.Migrations.CreateHabits do
  use Ecto.Migration

  def change do
    create table(:habits) do
      add :user_id, references(:users, on_delete: :delete_all), null: false
      add :name, :string, null: false
      add :interval_count, :integer, null: false
      add :interval_unit, :string, null: false

      timestamps(type: :utc_datetime)
    end

    create index(:habits, [:user_id])
    create constraint(:habits, :interval_count_is_positive, check: "interval_count > 0")

    create table(:completions) do
      add :habit_id, references(:habits, on_delete: :delete_all), null: false
      add :completed_on, :date, null: false

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create unique_index(:completions, [:habit_id, :completed_on])
  end
end
