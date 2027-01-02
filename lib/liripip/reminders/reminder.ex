defmodule Liripip.Reminders.Reminder do
  @moduledoc """
  Whether and when someone wants a daily email about what is due.

  People without one have never turned reminders on.
  """
  use Ecto.Schema
  import Ecto.Changeset

  schema "reminders" do
    field :enabled, :boolean, default: false
    # In the user's timezone
    field :hour, :integer, default: 8
    # When to look at it next, which is `nil` while it is off
    field :next_at, :utc_datetime
    # The last day that was dealt with, where the user was, so that changing
    # the hour or timezone doesn't lead to a second email that day
    field :last_day, :date
    # How many times sending failed since an email was last sent or given up on
    field :failures, :integer, default: 0

    belongs_to :user, Liripip.Accounts.User

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(reminder, attrs) do
    reminder
    |> cast(attrs, [:enabled, :hour])
    |> validate_required([:enabled, :hour])
    |> validate_inclusion(:hour, 0..23)
  end

  @doc """
  The first time after `now` to send a reminder on a day that hasn't had one.
  """
  def next_at(%{hour: hour, last_day: last_day}, timezone, now) do
    today = now |> DateTime.shift_zone!(timezone) |> DateTime.to_date()
    today_at = at(today, hour, timezone)

    cond do
      last_day && Date.compare(last_day, today) != :lt ->
        at(Date.add(last_day, 1), hour, timezone)

      DateTime.after?(today_at, now) ->
        today_at

      true ->
        at(Date.add(today, 1), hour, timezone)
    end
  end

  @doc """
  When an hour comes on a day in a timezone, in UTC.

  If the clock skips it, that is when the clock has just changed. If the hour
  comes twice, it is the first time.
  """
  def at(day, hour, timezone) do
    time =
      case DateTime.new(day, Time.new!(hour, 0, 0), timezone) do
        {:ok, time} -> time
        {:ambiguous, first, _second} -> first
        {:gap, _before, just_after} -> just_after
      end

    time |> DateTime.shift_zone!("Etc/UTC") |> DateTime.truncate(:second)
  end
end
