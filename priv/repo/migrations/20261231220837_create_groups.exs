defmodule Liripip.Repo.Migrations.CreateGroups do
  use Ecto.Migration

  def change do
    create table(:groups) do
      add :user_id, references(:users, on_delete: :delete_all), null: false
      add :name, :string, null: false
      add :position, :integer, null: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:groups, [:user_id, "lower(name)"], name: :groups_user_id_name_index)

    alter table(:habits) do
      add :group_id, references(:groups, on_delete: :nilify_all)
    end

    create index(:habits, [:group_id])
  end
end
