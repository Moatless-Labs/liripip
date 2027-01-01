defmodule Liripip.Repo.Migrations.AddDescriptionToHabits do
  use Ecto.Migration

  def change do
    alter table(:habits) do
      add :description, :text
    end
  end
end
