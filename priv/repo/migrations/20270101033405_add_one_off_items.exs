defmodule Liripip.Repo.Migrations.AddOneOffItems do
  use Ecto.Migration

  def change do
    alter table(:habits) do
      add :kind, :string, null: false, default: "interval"
      modify :interval_count, :integer, null: true, from: {:integer, null: false}
      modify :interval_unit, :string, null: true, from: {:string, null: false}
      add :due_on, :date
      add :added_on, :date
    end

    create constraint(:habits, :fields_of_kind,
             check: """
             CASE kind
             WHEN 'interval' THEN interval_count IS NOT NULL AND interval_unit IS NOT NULL
             WHEN 'once' THEN due_on IS NOT NULL AND added_on IS NOT NULL
             ELSE false
             END
             """
           )
  end
end
