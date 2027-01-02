defmodule Liripip.Reminders do
  @moduledoc """
  The daily email about what is due, for those who turned it on.
  """

  import Ecto.Query, warn: false

  require Logger

  alias Liripip.Accounts
  alias Liripip.Accounts.{Scope, User, UserNotifier}
  alias Liripip.Habits
  alias Liripip.Reminders.Reminder
  alias Liripip.Repo

  # How many emails to send at once. Mail services limit requests per second.
  @at_once 4

  # The mail library itself waits up to 20 minutes for each answer
  @send_timeout :timer.minutes(1)

  # Together with a check every 15 minutes, this keeps trying for 3 hours, but
  # not past midnight where the user is.
  # Less than 15 minutes, so that the next check certainly finds it.
  @retry_after_minutes 10
  @max_retries 12

  @doc """
  The user's reminder, which is off if they never chose anything.
  """
  def get_reminder(%Scope{user: user}),
    do: Repo.get_by(Reminder, user_id: user.id) || %Reminder{user_id: user.id}

  @doc """
  Returns an `%Ecto.Changeset{}` for the reminder settings.
  """
  def change_reminder(%Reminder{} = reminder, attrs \\ %{}),
    do: Reminder.changeset(reminder, attrs)

  @doc """
  Turns the reminder on or off, or moves it to another hour.

  Turning it on is refused with `:unavailable` if this installation has no
  email, or if the address isn't confirmed: it may belong to a stranger.
  """
  def save_reminder(%Scope{user: user}, attrs, now \\ DateTime.utc_now()) do
    Repo.transact(fn ->
      # Locked, because the first save has no reminder to lock yet. Also read
      # again, because the user in the scope may be from before a change.
      user = Repo.one!(from u in User, where: u.id == ^user.id, lock: "FOR UPDATE")
      reminder = lock_reminder(user) || %Reminder{user_id: user.id}

      with {:ok, changed} <-
             reminder |> Reminder.changeset(attrs) |> Ecto.Changeset.apply_action(:update),
           :ok <- check_available(changed, user) do
        reminder
        |> Reminder.changeset(attrs)
        |> put_next_at(user, now)
        |> Repo.insert_or_update()
      end
    end)
  end

  defp lock_reminder(user),
    do: Repo.one(from r in Reminder, where: r.user_id == ^user.id, lock: "FOR UPDATE")

  defp check_available(%{enabled: false}, _user), do: :ok

  defp check_available(_reminder, user),
    do: if(available?(user), do: :ok, else: {:error, :unavailable})

  @doc """
  Whether reminders can be sent to the user.
  """
  def available?(%User{} = user), do: Accounts.mail_enabled?() and user.confirmed_at != nil

  defp put_next_at(changeset, user, now) do
    reminder = Ecto.Changeset.apply_changes(changeset)

    cond do
      not reminder.enabled -> Ecto.Changeset.change(changeset, next_at: nil, failures: 0)
      waiting_for_retry?(reminder, user, now) -> changeset
      true -> put_fresh_next_at(changeset, reminder, user, now)
    end
  end

  defp put_fresh_next_at(changeset, reminder, user, now) do
    next_at = Reminder.next_at(reminder, user.timezone, now)
    Ecto.Changeset.change(changeset, next_at: next_at, failures: 0)
  end

  # Today's email failed and is still to be sent, also at the new hour
  defp waiting_for_retry?(%{failures: failures, next_at: next_at} = reminder, user, now) do
    today = Habits.local_date(now, Scope.for_user(user))
    failures > 0 and next_at != nil and send_today?(reminder, user, today, now)
  end

  @doc """
  Keeps the reminder at the same hour after the user moved to another timezone.

  Must be called in the transaction that changes the timezone.
  """
  def follow_timezone(%User{} = user, now \\ DateTime.utc_now()) do
    with %Reminder{} = reminder <- lock_reminder(user),
         do: reminder |> Ecto.Changeset.change() |> put_next_at(user, now) |> Repo.update!()

    :ok
  end

  @doc """
  Turns off the reminder of the user with the given id, if it is on.
  """
  def turn_off(user_id) do
    Repo.update_all(from(r in Reminder, where: r.user_id == ^user_id),
      set: [enabled: false, next_at: nil, failures: 0, updated_at: DateTime.utc_now(:second)]
    )

    :ok
  end

  @doc """
  Sends all reminders whose time has come.

  `links` is a module with `app/0` and `turn_off/1`, which make the links in
  the email. Several copies of the app can do this at the same time.

  If the mail server takes longer than the `:send_timeout` in milliseconds, the
  rest is left for the next time. Otherwise each email could take that long.
  """
  def send_due(links, now \\ DateTime.utc_now(), opts \\ []) do
    timeout = Keyword.get(opts, :send_timeout, @send_timeout)

    now
    |> due_ids()
    |> Enum.chunk_every(@at_once)
    |> Enum.reduce_while(:ok, fn ids, :ok ->
      claims = Enum.flat_map(ids, &claim_safely(&1, now))

      if claims |> send_all(links, now, timeout) |> Enum.member?(:timeout),
        do: {:halt, :ok},
        else: {:cont, :ok}
    end)
  end

  defp due_ids(now), do: now |> due_query() |> select([r], r.id) |> Repo.all()

  defp due_query(now), do: from(r in Reminder, where: r.next_at <= ^now, order_by: r.next_at)

  # Sends in other processes, which can be stopped, but deals with failures here
  defp send_all(claims, links, now, timeout) do
    Liripip.TaskSupervisor
    |> Task.Supervisor.async_stream_nolink(
      claims,
      fn {_before, _claimed, user} -> send_safely(user, links, now) end,
      max_concurrency: @at_once,
      timeout: timeout,
      on_timeout: :kill_task
    )
    |> Enum.zip_with(claims, fn result, {before, claimed, _user} ->
      case result do
        {:ok, :ok} ->
          :ok

        {:ok, :error} ->
          try_again_later(before, claimed, now)
          :error

        {:exit, reason} ->
          Logger.error("Sending reminder #{claimed.id} was stopped: #{inspect(reason)}")
          try_again_later(before, claimed, now)
          reason
      end
    end)
  end

  defp send_safely(user, links, now) do
    with [_ | _] = habits <- due_habits(user, now),
         {:error, _logged} <-
           UserNotifier.deliver_reminder(user, habits, links.app(), links.turn_off(user.id)) do
      :error
    else
      _sent_or_nothing_due -> :ok
    end
  rescue
    # Left to crash, the log would show the user
    error ->
      Logger.error("Could not send a reminder: #{Exception.message(error)}")
      :error
  end

  # One that can't be claimed must not keep the others from being sent
  defp claim_safely(id, now) do
    case claim(id, now) do
      {:ok, {_before, _claimed, _user} = claim} -> [claim]
      _taken_or_not_today -> []
    end
  rescue
    error ->
      Logger.error("Could not prepare reminder #{id}: #{Exception.message(error)}")
      []
  end

  # Moves the reminder on to the next day before sending anything, so that
  # nobody else sends it. If the app stops in between, the email is lost,
  # which is better than sending it twice.
  defp claim(id, now) do
    Repo.transact(fn ->
      query = from r in due_query(now), where: r.id == ^id, lock: "FOR UPDATE SKIP LOCKED"

      with %Reminder{} = reminder <- Repo.one(query) do
        user = Repo.get!(User, reminder.user_id)
        today = Habits.local_date(now, Scope.for_user(user))
        send? = send_today?(reminder, user, today, now)
        last_day = if send?, do: today, else: reminder.last_day
        next_at = Reminder.next_at(%{reminder | last_day: last_day}, user.timezone, now)

        claimed =
          reminder
          |> Ecto.Changeset.change(last_day: last_day, next_at: next_at, failures: 0)
          |> Repo.update!()

        # At midnight, since what was due today may be wrong tomorrow
        if not send? and reminder.failures > 0, do: log_gave_up(reminder, reminder.failures)

        # Not an error, which would undo moving it on
        {:ok, if(send?, do: {reminder, claimed, user}, else: :not_today)}
      else
        nil -> {:error, :taken}
      end
    end)
  end

  # After a while without the server, the time may have been on an earlier day.
  # Then only today's counts, which may be yet to come.
  defp send_today?(reminder, user, today, now) do
    available?(user) and
      (reminder.last_day == nil or Date.before?(reminder.last_day, today)) and
      not DateTime.after?(Reminder.at(today, reminder.hour, user.timezone), now)
  end

  defp due_habits(user, now) do
    scope = Scope.for_user(user)
    scope |> Habits.list_habits(Habits.local_date(now, scope)) |> Enum.filter(&due?/1)
  end

  defp due?(habit), do: habit.urgency.days_left <= 0

  defp try_again_later(%{failures: failures} = reminder, _claimed, _now)
       when failures >= @max_retries,
       do: log_gave_up(reminder, failures + 1)

  # Unless it was turned off or changed in the meantime
  defp try_again_later(before, claimed, now) do
    Repo.update_all(
      from(r in Reminder, where: r.id == ^claimed.id and r.next_at == ^claimed.next_at),
      set: [
        next_at: now |> DateTime.add(@retry_after_minutes, :minute) |> DateTime.truncate(:second),
        last_day: before.last_day,
        failures: before.failures + 1
      ]
    )
  end

  defp log_gave_up(reminder, attempts),
    do: Logger.error("Gave up on reminder #{reminder.id} for the day after #{attempts} attempts")
end
