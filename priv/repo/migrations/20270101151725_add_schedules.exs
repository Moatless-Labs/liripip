defmodule Liripip.Repo.Migrations.AddSchedules do
  use Ecto.Migration

  @interval "WHEN 'interval' THEN interval_count IS NOT NULL AND interval_unit IS NOT NULL"
  @once "WHEN 'once' THEN due_on IS NOT NULL AND added_on IS NOT NULL"
  @schedule """
  WHEN 'schedule' THEN scheduled_on IS NOT NULL AND
    CASE schedule
    WHEN 'weekly' THEN on_weekday IS NOT NULL
    WHEN 'monthly' THEN on_day IS NOT NULL
    WHEN 'monthly_weekday' THEN on_week IS NOT NULL AND on_weekday IS NOT NULL
    WHEN 'yearly' THEN on_month IS NOT NULL AND on_day IS NOT NULL
    ELSE false
    END
  """

  def up do
    for table <- [:habits, :past_intervals] do
      alter table(table) do
        add :schedule, :string
        add :on_weekday, :integer
        add :on_day, :integer
        add :on_week, :integer
        add :on_month, :integer
        add :scheduled_on, :date
      end
    end

    alter table(:past_intervals) do
      add :kind, :string, null: false, default: "interval"
      modify :interval_count, :integer, null: true
      modify :interval_unit, :string, null: true
    end

    drop constraint(:habits, :fields_of_kind)
    check(:habits, [@interval, @once, @schedule])
    check(:past_intervals, [@interval, @schedule])
  end

  def down do
    drop constraint(:past_intervals, :fields_of_kind)
    drop constraint(:habits, :fields_of_kind)
    check(:habits, [@interval, @once])

    alter table(:past_intervals) do
      remove :kind
      modify :interval_count, :integer, null: false
      modify :interval_unit, :string, null: false
    end

    for table <- [:habits, :past_intervals] do
      alter table(table) do
        remove :schedule
        remove :on_weekday
        remove :on_day
        remove :on_week
        remove :on_month
        remove :scheduled_on
      end
    end
  end

  defp check(table, kinds) do
    create constraint(table, :fields_of_kind,
             check: "CASE kind #{Enum.join(kinds, "\n")} ELSE false END"
           )
  end
end
