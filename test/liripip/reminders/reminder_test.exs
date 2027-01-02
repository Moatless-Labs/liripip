defmodule Liripip.Reminders.ReminderTest do
  use ExUnit.Case, async: true

  alias Liripip.Reminders.Reminder

  @unusual ~w(Asia/Kolkata Asia/Kathmandu Asia/Tehran Asia/Kabul Asia/Yangon Asia/Colombo
              Australia/Adelaide Australia/Darwin Australia/Eucla Australia/Lord_Howe
              America/St_Johns Pacific/Chatham Pacific/Marquesas)

  defp next_at(timezone, now, attrs \\ []),
    do: Reminder.next_at(struct!(%Reminder{hour: 8}, attrs), timezone, now)

  test "is today if the hour is still to come, and otherwise tomorrow" do
    assert next_at("Etc/UTC", ~U[2027-03-01 07:59:59Z]) == ~U[2027-03-01 08:00:00Z]
    assert next_at("Etc/UTC", ~U[2027-03-01 08:00:00Z]) == ~U[2027-03-02 08:00:00Z]
  end

  test "is a whole hour where the user is" do
    now = ~U[2027-03-01 00:00:00Z]
    assert next_at("Asia/Kolkata", now) == ~U[2027-03-01 02:30:00Z]
    assert next_at("Asia/Kathmandu", now) == ~U[2027-03-01 02:15:00Z]
    assert next_at("America/Chicago", now) == ~U[2027-03-01 14:00:00Z]
  end

  test "is not on a day that was dealt with" do
    now = ~U[2027-03-01 06:00:00Z]
    assert next_at("Etc/UTC", now, last_day: ~D[2027-03-01]) == ~U[2027-03-02 08:00:00Z]
    assert next_at("Etc/UTC", now, last_day: ~D[2027-02-28]) == ~U[2027-03-01 08:00:00Z]
    # Travelling west can make it yesterday again
    assert next_at("Etc/UTC", now, last_day: ~D[2027-03-02]) == ~U[2027-03-03 08:00:00Z]
  end

  test "comes exactly once on days when the clocks change" do
    for {timezone, first_day} <- [
          {"Europe/Copenhagen", ~D[2027-03-26]},
          {"Europe/Copenhagen", ~D[2027-10-29]},
          {"America/Chicago", ~D[2027-03-12]},
          {"Australia/Lord_Howe", ~D[2027-10-01]},
          {"Australia/Lord_Howe", ~D[2027-04-02]},
          # Changes at midnight
          {"America/Havana", ~D[2027-03-12]}
        ],
        hour <- 0..23 do
      days = for n <- 0..4, do: Date.add(first_day, n)
      start = DateTime.add(Reminder.at(first_day, hour, timezone), -1)

      {reminders, _} =
        Enum.map_reduce(days, {start, nil}, fn day, {now, last_day} ->
          next = Reminder.next_at(%Reminder{hour: hour, last_day: last_day}, timezone, now)
          {next, {next, day}}
        end)

      local = Enum.map(reminders, &DateTime.shift_zone!(&1, timezone))
      assert Enum.map(local, &DateTime.to_date/1) == days
      # The scheduler looks every quarter of an hour
      assert Enum.all?(reminders, &(rem(&1.minute, 15) == 0 and &1.second == 0))
    end
  end

  test "whole hours fall on a quarter of an hour in timezones with unusual offsets" do
    for timezone <- @unusual, hour <- [0, 8] do
      assert rem(Reminder.at(~D[2027-01-15], hour, timezone).minute, 15) == 0
      assert rem(Reminder.at(~D[2027-07-15], hour, timezone).minute, 15) == 0
    end
  end
end
