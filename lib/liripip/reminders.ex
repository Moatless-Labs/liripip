defmodule Liripip.Reminders do
  @moduledoc """
  The daily email about what is due, for those who turned it on.
  """

  import Ecto.Query, warn: false

  alias Liripip.Accounts
  alias Liripip.Accounts.{Scope, User}
  alias Liripip.Reminders.Reminder
  alias Liripip.Repo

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
    next_at = if reminder.enabled, do: Reminder.next_at(reminder, user.timezone, now)
    Ecto.Changeset.change(changeset, next_at: next_at, failures: 0)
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
end
