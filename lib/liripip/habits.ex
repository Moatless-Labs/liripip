defmodule Liripip.Habits do
  @moduledoc """
  Habits and their completions.

  Every function takes the caller's scope and only reaches that user's data.
  All rules live here rather than in the web layer, so that other clients can
  share them.
  """

  import Ecto.Query, warn: false

  alias Liripip.Accounts.{Scope, User}
  alias Liripip.Habits.{Completion, Habit, Urgency}
  alias Liripip.Repo

  @doc """
  Subscribes to `:habits_changed` messages, sent when any of the user's habits
  or completions change.
  """
  def subscribe(%Scope{} = scope), do: Phoenix.PubSub.subscribe(Liripip.PubSub, topic(scope))

  defp topic(%Scope{user: user}), do: "user:#{user.id}:habits"

  defp broadcast(scope),
    do: Phoenix.PubSub.broadcast(Liripip.PubSub, topic(scope), :habits_changed)

  @doc """
  The current date where the user is.
  """
  def today(%Scope{user: user}), do: user.timezone |> DateTime.now!() |> DateTime.to_date()

  @doc """
  Lists habits with their urgency on the given day, leaving out archived ones.

  They can be sorted by:

    * `:urgency` - the largest share of the interval passed first
    * `:due_date` - the earliest first
    * `:name` - from A to Z, ignoring case
    * `:last_done` - the longest ago first
  """
  def list_habits(%Scope{} = scope, today, sort \\ :urgency) do
    scope
    |> active_query()
    |> Repo.all()
    |> Enum.map(&put_urgency(&1, today))
    |> Enum.sort_by(&{sort_key(&1, sort), urgency_key(&1)})
  end

  defp sort_key(_habit, :urgency), do: nil
  defp sort_key(habit, :due_date), do: habit.urgency.days_left
  defp sort_key(habit, :name), do: String.downcase(habit.name)
  defp sort_key(habit, :last_done), do: Date.to_gregorian_days(habit.last_completed_on)

  # Also breaks ties in the other orders. Ends with the id, so that no two
  # habits are equal.
  defp urgency_key(%Habit{urgency: urgency} = habit),
    do: {-urgency.progress, urgency.days_left, String.downcase(habit.name), habit.id}

  @doc """
  The order the user chose for their habits.

  Read from the database, because the user in the scope may be from before it
  was changed on another device.
  """
  def get_sort(%Scope{user: user}),
    do: Repo.one!(from u in User, where: u.id == ^user.id, select: u.habit_sort)

  @doc """
  Saves the order for the user's habits. An unknown one becomes `:urgency`.
  """
  def put_sort(%Scope{user: user} = scope, sort) do
    sort = User |> Ecto.Enum.values(:habit_sort) |> Enum.find(:urgency, &(to_string(&1) == sort))
    Repo.update_all(from(u in User, where: u.id == ^user.id), set: [habit_sort: sort])
    tap_ok({:ok, sort}, scope)
  end

  @doc """
  Lists archived habits, the latest one to be archived first.
  """
  def list_archived_habits(%Scope{} = scope) do
    from([habit: h] in habits_query(scope),
      where: not is_nil(h.archived_at),
      order_by: [desc: h.archived_at, desc: h.id]
    )
    |> Repo.all()
  end

  @doc """
  Whether the user has any archived habits.
  """
  def any_archived?(%Scope{user: user}),
    do: Repo.exists?(from h in Habit, where: h.user_id == ^user.id and not is_nil(h.archived_at))

  @doc """
  Gets one habit with its urgency on the given day.

  Returns `nil` if it does not exist, is archived, or belongs to someone else.
  """
  def get_habit(%Scope{} = scope, id, today) do
    if habit = scope |> active_query() |> Repo.get(id), do: put_urgency(habit, today)
  end

  defp active_query(scope),
    do: from([habit: h] in habits_query(scope), where: is_nil(h.archived_at))

  defp habits_query(scope) do
    latest =
      from c in Completion,
        where: c.habit_id == parent_as(:habit).id,
        select: %{completed_on: max(c.completed_on)}

    from h in Habit,
      as: :habit,
      where: h.user_id == ^scope.user.id,
      inner_lateral_join: c in subquery(latest),
      on: true,
      select_merge: %{last_completed_on: c.completed_on}
  end

  defp put_urgency(habit, today), do: %{habit | urgency: Urgency.new(habit, today)}

  @doc """
  Creates a habit along with its first completion, `last_completed_on`.
  """
  def create_habit(%Scope{} = scope, attrs) do
    changeset = change_new_habit(scope, attrs)
    last_completed_on = Ecto.Changeset.get_field(changeset, :last_completed_on)

    changeset
    |> Ecto.Changeset.put_assoc(:completions, [%Completion{completed_on: last_completed_on}])
    |> Repo.insert()
    |> tap_ok(scope)
  end

  @doc """
  A changeset for the new habit form. The habit counts as done today by default.
  """
  def change_new_habit(%Scope{} = scope, attrs \\ %{}) do
    today = today(scope)

    Habit.create_changeset(
      %Habit{user_id: scope.user.id, last_completed_on: today},
      attrs,
      today
    )
  end

  @doc """
  Updates the name or interval of a habit.
  """
  def update_habit(%Scope{} = scope, %Habit{} = habit, attrs) do
    authorize!(scope, habit)
    habit |> Habit.changeset(attrs) |> Repo.update() |> tap_ok(scope)
  end

  @doc """
  A changeset for the edit habit form.
  """
  def change_habit(%Scope{} = scope, %Habit{} = habit, attrs \\ %{}) do
    authorize!(scope, habit)
    Habit.changeset(habit, attrs)
  end

  @doc """
  Deletes a habit and its history. Succeeds if it is already gone.
  """
  def delete_habit(%Scope{} = scope, %Habit{} = habit) do
    authorize!(scope, habit)
    habit |> Repo.delete(allow_stale: true) |> tap_ok(scope)
  end

  @doc """
  Puts a habit away without losing its history.

  Returns `{:error, :not_found}` if it no longer exists.
  """
  def archive_habit(%Scope{} = scope, %Habit{} = habit),
    do: set_archived_at(scope, habit, DateTime.utc_now(:second))

  @doc """
  Brings back an archived habit. It is due as if it had never been away.

  Returns `{:error, :not_found}` if it no longer exists.
  """
  def restore_habit(%Scope{} = scope, %Habit{} = habit), do: set_archived_at(scope, habit, nil)

  defp set_archived_at(scope, habit, archived_at) do
    authorize!(scope, habit)
    query = from h in Habit, where: h.id == ^habit.id, select: h

    case Repo.update_all(query, set: [archived_at: archived_at]) do
      {1, [habit]} -> tap_ok({:ok, habit}, scope)
      {0, []} -> {:error, :not_found}
    end
  end

  @doc """
  Records that a habit was done, today unless `completed_on` is given.

  Recording an older day than the latest one only adds to the history. Returns
  `{:error, :not_found}` if the habit was archived or no longer exists.
  """
  def complete_habit(%Scope{} = scope, %Habit{} = habit, attrs \\ nil) do
    authorize!(scope, habit)
    active = from h in Habit, where: h.id == ^habit.id and is_nil(h.archived_at)
    insert_completion(scope, active, habit, attrs || %{completed_on: today(scope)})
  end

  @doc """
  Puts back a completion that was just deleted, also if the habit was archived
  in the meantime.

  Returns `{:error, :not_found}` if the habit no longer exists.
  """
  def undo_delete_completion(%Scope{} = scope, %Completion{} = completion) do
    any = from h in Habit, where: h.id == ^completion.habit_id and h.user_id == ^scope.user.id
    habit = %Habit{id: completion.habit_id}
    attrs = %{completed_on: completion.completed_on}

    # Another tab may have recorded the same day again, which is just as good
    insert_completion(scope, any, habit, attrs,
      on_conflict: :nothing,
      conflict_target: [:habit_id, :completed_on]
    )
  end

  defp insert_completion(scope, habit_query, habit, attrs, opts \\ []) do
    Repo.transact(fn ->
      # Locked, so that it can't be archived or deleted in the meantime
      if Repo.exists?(lock(habit_query, "FOR SHARE")) do
        %Completion{habit_id: habit.id}
        |> Completion.changeset(attrs, today(scope))
        |> Repo.insert(opts)
      else
        {:error, :not_found}
      end
    end)
    |> tap_ok(scope)
  end

  @doc """
  A changeset for the form that records another day.
  """
  def change_completion(%Scope{} = scope, attrs \\ %{}) do
    Completion.changeset(%Completion{}, attrs, today(scope))
  end

  @doc """
  Lists the latest completions of a habit, newest first.

  Returns at most `limit` of them, and whether there are older ones.
  """
  def list_completions(%Scope{} = scope, %Habit{} = habit, limit) do
    authorize!(scope, habit)

    {completions, older} =
      from(c in Completion,
        where: c.habit_id == ^habit.id,
        order_by: [desc: c.completed_on],
        limit: ^(limit + 1)
      )
      |> Repo.all()
      |> Enum.split(limit)

    {completions, older != []}
  end

  @doc """
  Deletes a completion that was recorded by mistake, and returns it.

  The only completion of a habit can't be deleted, since the due date would
  have nothing to count from. Returns `{:error, :archived}` if the habit is
  archived.
  """
  def delete_completion(%Scope{} = scope, completion_id),
    do: do_delete_completion(scope, completion_id, false)

  @doc """
  Takes back a completion that was just recorded, also if the habit was archived
  in the meantime.
  """
  def undo_complete_habit(%Scope{} = scope, %Completion{id: id}),
    do: do_delete_completion(scope, id, true)

  defp do_delete_completion(scope, completion_id, archived_too?) do
    Repo.transact(fn ->
      # Locking the habit stops two deletions from each leaving the other's completion
      completion =
        Repo.one(
          from c in Completion,
            join: h in assoc(c, :habit),
            where: h.user_id == ^scope.user.id and c.id == ^completion_id,
            preload: [habit: h],
            lock: fragment("FOR UPDATE OF ?", h)
        )

      cond do
        is_nil(completion) -> {:error, :not_found}
        completion.habit.archived_at && not archived_too? -> {:error, :archived}
        only_completion?(completion) -> {:error, :only_completion}
        true -> Repo.delete(completion, allow_stale: true)
      end
    end)
    |> tap_ok(scope)
  end

  defp only_completion?(%Completion{habit_id: habit_id}),
    do: Repo.aggregate(from(c in Completion, where: c.habit_id == ^habit_id), :count) == 1

  defp authorize!(%Scope{user: %{id: user_id}}, %Habit{user_id: user_id}), do: :ok

  defp tap_ok(result, scope) do
    with {:ok, _} <- result, do: broadcast(scope)
    result
  end
end
