defmodule Liripip.Repo.Migrations.AddHabitSortToUsers do
  use Ecto.Migration

  def change do
    alter table(:users) do
      add :habit_sort, :string, null: false, default: "urgency"
    end
  end
end
