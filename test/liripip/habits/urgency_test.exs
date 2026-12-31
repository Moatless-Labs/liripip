defmodule Liripip.Habits.UrgencyTest do
  use ExUnit.Case, async: true

  alias Liripip.Habits.{Habit, Urgency}

  defp urgency(count, unit, last, today) do
    Urgency.new(
      %Habit{interval_count: count, interval_unit: unit, last_completed_on: last},
      today
    )
  end

  test "months and years follow the calendar" do
    for {count, unit, last, due} <- [
          {10, :day, ~D[2026-12-25], ~D[2027-01-04]},
          {2, :week, ~D[2026-02-20], ~D[2026-03-06]},
          {3, :month, ~D[2026-01-15], ~D[2026-04-15]},
          {1, :month, ~D[2026-01-31], ~D[2026-02-28]},
          {1, :month, ~D[2028-01-31], ~D[2028-02-29]},
          {1, :year, ~D[2028-02-29], ~D[2029-02-28]}
        ] do
      assert urgency(count, unit, last, last).due_on == due
    end
  end

  test "progress runs from 0 when done, through 1 when due, and beyond" do
    last = ~D[2026-03-01]
    at = fn days -> urgency(10, :day, last, Date.add(last, days)) end

    assert %{progress: +0.0, days_left: 10, days_since: 0} = at.(0)
    assert %{progress: 0.5, days_left: 5} = at.(5)
    assert %{progress: 1.0, days_left: 0} = at.(10)
    assert %{progress: 1.5, days_left: -5, days_since: 15} = at.(15)
  end

  test "progress never drops below 0" do
    assert urgency(1, :day, ~D[2026-03-02], ~D[2026-03-01]).progress == 0.0
  end
end
