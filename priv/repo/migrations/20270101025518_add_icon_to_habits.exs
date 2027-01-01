defmodule Liripip.Repo.Migrations.AddIconToHabits do
  use Ecto.Migration

  def change do
    alter table(:habits) do
      add :icon, :string
    end
  end
end
