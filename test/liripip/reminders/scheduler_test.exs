defmodule Liripip.Reminders.SchedulerTest do
  use ExUnit.Case, async: true

  alias Liripip.Reminders.Scheduler

  test "waits until just after the next quarter of an hour" do
    for {now, next} <- [
          {~U[2027-03-01 08:00:01.000Z], ~U[2027-03-01 08:15:01.000Z]},
          {~U[2027-03-01 08:14:59.900Z], ~U[2027-03-01 08:15:01.000Z]},
          {~U[2027-03-01 23:50:00.000Z], ~U[2027-03-02 00:00:01.000Z]}
        ] do
      wait = now |> DateTime.to_unix(:millisecond) |> Scheduler.until_next()
      assert DateTime.add(now, wait, :millisecond) == next
    end
  end
end
