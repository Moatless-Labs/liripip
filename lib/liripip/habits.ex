defmodule Liripip.Habits do
  @moduledoc """
  Habits, their completions, and the groups they are in.

  Every function takes the caller's scope and only reaches that user's data.
  All rules live here rather than in the web layer, so that other clients can
  share them.
  """

  import Ecto.Query, warn: false

  alias Liripip.Accounts.{Scope, User}

  alias Liripip.Habits.{
    ArchivePeriod,
    Completion,
    Group,
    Habit,
    PastInterval,
    Statistics,
    Urgency
  }

  alias Liripip.Repo

  @doc """
  Subscribes to `:habits_changed` messages, sent when any of the user's habits,
  completions or groups change.
  """
  def subscribe(%Scope{} = scope), do: Phoenix.PubSub.subscribe(Liripip.PubSub, topic(scope))

  defp topic(%Scope{user: user}), do: "user:#{user.id}:habits"

  defp broadcast(scope),
    do: Phoenix.PubSub.broadcast(Liripip.PubSub, topic(scope), :habits_changed)

  @doc """
  The current date where the user is.
  """
  def today(%Scope{} = scope), do: local_date(DateTime.utc_now(), scope)

  @doc """
  The date that a time falls on where the user is.
  """
  def local_date(datetime, %Scope{user: user}),
    do: datetime |> DateTime.shift_zone!(user.timezone) |> DateTime.to_date()

  @doc """
  Lists habits with their urgency on the given day, leaving out archived and
  finished ones.

  They can be sorted by:

    * `:urgency` - the largest share of the interval passed first
    * `:due_date` - the earliest first
    * `:name` - from A to Z, ignoring case
    * `:last_done` - the longest ago first, after those that were never done
  """
  def list_habits(%Scope{} = scope, today, sort \\ :urgency) do
    scope
    |> active_query()
    |> Repo.all()
    |> put_urgencies(today)
    |> Enum.sort_by(&{sort_key(&1, sort), urgency_key(&1)})
  end

  defp sort_key(_habit, :urgency), do: nil
  defp sort_key(habit, :due_date), do: habit.urgency.days_left
  defp sort_key(habit, :name), do: String.downcase(habit.name)
  defp sort_key(%{last_completed_on: nil}, :last_done), do: 0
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
    today = today(scope)

    from([habit: h] in habits_query(scope),
      where: not is_nil(h.archived_at),
      order_by: [desc: h.archived_at, desc: h.id]
    )
    |> Repo.all()
    |> put_urgencies(today)
  end

  @doc """
  Lists finished one-off items, the latest one to be done first. Archived ones
  are in the archive instead.
  """
  def list_done_habits(%Scope{} = scope) do
    today = today(scope)

    from([latest: c, habit: h] in done_query(scope), order_by: [desc: c.completed_on, desc: h.id])
    |> Repo.all()
    |> put_urgencies(today)
  end

  @doc """
  Whether the user has any finished one-off items outside the archive.
  """
  def any_done?(%Scope{} = scope), do: scope |> done_query() |> Repo.exists?()

  @doc """
  Whether the user has any habits that repeat, archived or not.
  """
  def any_repeating?(%Scope{user: user}),
    do: Repo.exists?(from h in Habit, where: h.user_id == ^user.id and h.kind != :once)

  @doc """
  Whether the user has any archived habits.
  """
  def any_archived?(%Scope{user: user}),
    do: Repo.exists?(from h in Habit, where: h.user_id == ^user.id and not is_nil(h.archived_at))

  @doc """
  Gets one habit with its urgency on the given day.

  Returns `nil` if it does not exist, is archived or finished, or belongs to
  someone else.
  """
  def get_habit(%Scope{} = scope, id, today) do
    if habit = scope |> active_query() |> Repo.get(id), do: put_urgency(habit, today)
  end

  @doc """
  Like `get_habit/3`, but also finds archived and finished habits.
  """
  def get_any_habit(%Scope{} = scope, id, today) do
    if habit = scope |> habits_query() |> Repo.get(id), do: put_urgency(habit, today)
  end

  defp active_query(scope) do
    from [habit: h, latest: c] in habits_query(scope),
      where: is_nil(h.archived_at) and (h.kind != :once or is_nil(c.completed_on))
  end

  defp done_query(scope) do
    from [habit: h, latest: c] in habits_query(scope),
      where: is_nil(h.archived_at) and h.kind == :once and not is_nil(c.completed_on)
  end

  defp habits_query(scope) do
    latest =
      from c in Completion,
        where: c.habit_id == parent_as(:habit).id,
        select: %{completed_on: max(c.completed_on)}

    from h in Habit,
      as: :habit,
      where: h.user_id == ^scope.user.id,
      inner_lateral_join: c in subquery(latest),
      as: :latest,
      on: true,
      select_merge: %{last_completed_on: c.completed_on}
  end

  defp put_urgency(habit, today), do: hd(put_urgencies([habit], today))

  defp put_urgencies(habits, today) do
    ids = for %{kind: :schedule, id: id} <- habits, do: id

    days =
      from(c in Completion, where: c.habit_id in ^ids, select: {c.habit_id, c.completed_on})
      |> Repo.all()
      |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))

    for habit <- habits,
        do: %{habit | urgency: Urgency.new(habit, today, Map.get(days, habit.id, []))}
  end

  @doc """
  Creates a habit. One with an interval gets its first completion along with it,
  `last_completed_on`. Others can be new.

  It can be put in a group with `group_id`, or in a new one with
  `new_group_name`, which takes precedence.
  """
  def create_habit(%Scope{} = scope, attrs) do
    scope
    |> change_new_habit(attrs)
    |> Habit.start_schedule(today(scope))
    |> put_first_completion()
    |> save_in_group(scope, &Repo.insert/1)
  end

  defp put_first_completion(changeset) do
    if Ecto.Changeset.get_field(changeset, :kind) != :interval do
      changeset
    else
      last = Ecto.Changeset.get_field(changeset, :last_completed_on)
      Ecto.Changeset.put_assoc(changeset, :completions, [%Completion{completed_on: last}])
    end
  end

  # Together, so that a new group doesn't stay behind if the habit can't be saved
  defp save_in_group(changeset, scope, save) do
    Repo.transact(fn -> changeset |> put_group(scope) |> save.() end) |> tap_ok(scope)
  end

  defp put_group(%{valid?: true, changes: %{new_group_name: name}} = changeset, scope) do
    case insert_group(scope, %{name: name}) do
      {:ok, group} ->
        Ecto.Changeset.put_change(changeset, :group_id, group.id)

      {:error, %{errors: errors}} ->
        Enum.reduce(errors, changeset, fn {:name, {message, opts}}, changeset ->
          Ecto.Changeset.add_error(changeset, :new_group_name, message, opts)
        end)
    end
  end

  defp put_group(%{valid?: true, changes: %{group_id: id}} = changeset, scope)
       when not is_nil(id) do
    if Repo.exists?(from g in Group, where: g.id == ^id and g.user_id == ^scope.user.id),
      do: changeset,
      else: Ecto.Changeset.add_error(changeset, :group_id, "This group was deleted.")
  end

  defp put_group(changeset, _scope), do: changeset

  @doc """
  A changeset for the new habit form. A habit with an interval counts as done
  today by default.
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
  Updates a habit. See `create_habit/2` for groups.

  It can change between an interval and a schedule, and remembers what it had
  before. If it was never done, an interval needs `last_completed_on`.
  """
  def update_habit(%Scope{} = scope, %Habit{} = habit, attrs) do
    authorize!(scope, habit)

    scope
    |> change_habit(habit, attrs)
    |> Habit.start_schedule(today(scope))
    |> save_in_group(scope, fn changeset ->
      remember_interval(changeset, today(scope))

      with {:ok, habit} <- Repo.update(changeset) do
        ensure_completion(habit, changeset)
        {:ok, habit}
      end
    end)
  end

  # Nothing needs one until the habit gets an interval. Its row is locked.
  defp ensure_completion(%{kind: :interval} = habit, %{changes: %{kind: _}}) do
    unless Repo.exists?(from c in Completion, where: c.habit_id == ^habit.id),
      do: Repo.insert!(%Completion{habit_id: habit.id, completed_on: habit.last_completed_on})
  end

  defp ensure_completion(_habit, _changeset), do: nil

  defp remember_interval(%{valid?: true, data: habit, changes: changes}, today) do
    # Read again, because another tab may have changed it since the form was opened
    old =
      Repo.one(
        from h in Habit,
          where: h.id == ^habit.id,
          select: map(h, ^Habit.timing_fields()),
          lock: "FOR UPDATE"
      )

    if old && Map.merge(old, Map.take(changes, Map.keys(old))) != old do
      latest = from p in PastInterval, where: p.habit_id == ^habit.id, select: max(p.changed_on)
      # Moving to an earlier timezone can make today a day before the latest
      # change, but the changes have to stay in order
      changed_on = Enum.max([today, Repo.one(latest) || today], Date)

      # After a second change on one day, the first one of that day still says
      # what applied until then
      %PastInterval{habit_id: habit.id, changed_on: changed_on}
      |> Map.merge(old)
      |> Repo.insert!(on_conflict: :nothing, conflict_target: [:habit_id, :changed_on])
    end
  end

  defp remember_interval(_invalid, _today), do: nil

  @doc """
  A changeset for the edit habit form.
  """
  def change_habit(%Scope{} = scope, %Habit{} = habit, attrs \\ %{}) do
    authorize!(scope, habit)
    today = today(scope)
    # Like for a new habit, in case it gets an interval
    never_done? = is_nil(habit.last_completed_on)
    habit = if never_done?, do: %{habit | last_completed_on: today}, else: habit
    changeset = Habit.changeset(habit, attrs)

    if never_done? and Ecto.Changeset.get_field(changeset, :kind) == :interval,
      do: Habit.cast_last_completed_on(changeset, attrs, today),
      else: changeset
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
  def archive_habit(%Scope{} = scope, %Habit{} = habit) do
    update_locked(scope, habit, fn habit ->
      # Keeps the first time if another tab archived it already
      archived_at = habit.archived_at || DateTime.utc_now(:second)
      habit |> Ecto.Changeset.change(archived_at: archived_at) |> Repo.update()
    end)
  end

  @doc """
  Brings back an archived habit. It is due as if it had never been away.

  Remembers how long it was away, unless it is back on the same day. Returns
  `{:error, :not_found}` if it no longer exists.
  """
  def restore_habit(%Scope{} = scope, %Habit{} = habit) do
    update_locked(scope, habit, fn habit ->
      remember_archive_period(scope, habit)
      habit |> Ecto.Changeset.change(archived_at: nil) |> Repo.update()
    end)
  end

  @doc """
  Takes back that a habit was just archived, as if it never happened.

  Returns `{:error, :not_found}` if it no longer exists.
  """
  def undo_archive_habit(%Scope{} = scope, %Habit{} = habit) do
    update_locked(scope, habit, fn habit ->
      habit |> Ecto.Changeset.change(archived_at: nil) |> Repo.update()
    end)
  end

  defp remember_archive_period(_scope, %Habit{archived_at: nil}), do: nil
  # Only statistics need it
  defp remember_archive_period(_scope, %Habit{kind: :once}), do: nil

  defp remember_archive_period(scope, habit) do
    today = today(scope)
    last = from c in Completion, where: c.habit_id == ^habit.id, select: max(c.completed_on)
    # In another timezone than back then this can come out as a day before the
    # last completion, which can't be: archived habits aren't done
    archived_on = local_date(habit.archived_at, scope)
    archived_on = Enum.max([archived_on, Repo.one(last) || archived_on], Date)

    if Date.before?(archived_on, today),
      do:
        Repo.insert!(%ArchivePeriod{
          habit_id: habit.id,
          archived_on: archived_on,
          restored_on: today
        })
  end

  defp update_locked(scope, habit, update) do
    authorize!(scope, habit)

    Repo.transact(fn ->
      case Repo.one(from h in Habit, where: h.id == ^habit.id, lock: "FOR UPDATE") do
        nil -> {:error, :not_found}
        habit -> update.(habit)
      end
    end)
    |> tap_ok(scope)
  end

  @doc """
  Records that a habit was done, today unless `completed_on` is given.

  Recording an older day than the latest one only adds to the history. Returns
  `{:error, :not_found}` if the habit was archived or no longer exists, and
  `{:error, :already_done}` for something to do once that was done on another day.
  """
  def complete_habit(%Scope{} = scope, %Habit{} = habit, attrs \\ nil) do
    authorize!(scope, habit)
    active = from h in Habit, where: h.id == ^habit.id and is_nil(h.archived_at)
    insert_completion(scope, active, attrs || %{completed_on: today(scope)})
  end

  @doc """
  Puts back a completion that was just deleted, also if the habit was archived
  in the meantime.

  Returns `{:error, :not_found}` if the habit no longer exists.
  """
  def undo_delete_completion(%Scope{} = scope, %Completion{} = completion) do
    any = from h in Habit, where: h.id == ^completion.habit_id and h.user_id == ^scope.user.id
    attrs = %{completed_on: completion.completed_on}

    # Another tab may have recorded the same day again, which is just as good
    insert_completion(scope, any, attrs,
      on_conflict: :nothing,
      conflict_target: [:habit_id, :completed_on]
    )
  end

  defp insert_completion(scope, habit_query, attrs, opts \\ []) do
    Repo.transact(fn ->
      # Locked, so that it can't be archived, deleted or finished in the meantime
      if habit = Repo.one(lock(habit_query, "FOR UPDATE")) do
        changeset =
          Completion.changeset(%Completion{habit_id: habit.id}, attrs, today(scope))

        if changeset.valid? and done_on_other_day?(habit, changeset.changes.completed_on),
          do: {:error, :already_done},
          else: Repo.insert(changeset, opts)
      else
        {:error, :not_found}
      end
    end)
    |> tap_ok(scope)
  end

  defp done_on_other_day?(%Habit{kind: :once, id: id}, date),
    do: Repo.exists?(from c in Completion, where: c.habit_id == ^id and c.completed_on != ^date)

  defp done_on_other_day?(_repeating, _date), do: false

  @doc """
  Takes back that a one-off item was done, so that it is due again.

  Returns `{:error, :not_found}` if it isn't done or no longer exists, and
  `{:error, :archived}` if it is archived.
  """
  def reopen_habit(%Scope{} = scope, %Habit{kind: :once} = habit) do
    authorize!(scope, habit)

    case Repo.get_by(Completion, habit_id: habit.id) do
      nil -> {:error, :not_found}
      completion -> delete_completion(scope, completion.id)
    end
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

  The only completion of a habit with an interval can't be deleted, since the due
  date would have nothing to count from. Returns `{:error, :archived}` if the habit is
  archived.
  """
  def delete_completion(%Scope{} = scope, completion_id),
    do: do_delete_completion(scope, completion_id, false)

  @doc """
  Like `delete_completion/2`, for a day of a habit. Succeeds if nothing was
  recorded on that day.
  """
  def delete_completion_on(%Scope{} = scope, %Habit{} = habit, date) do
    authorize!(scope, habit)

    with %Completion{id: id} <- Repo.get_by(Completion, habit_id: habit.id, completed_on: date),
         {:error, reason} when reason != :not_found <- delete_completion(scope, id) do
      {:error, reason}
    else
      _ -> :ok
    end
  end

  @doc """
  Whether completing a habit failed only because that day is already recorded.
  """
  def already_recorded?(%Ecto.Changeset{errors: errors}) do
    match?([completed_on: {_, [{:constraint, :unique} | _]}], errors)
  end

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

  defp only_completion?(%Completion{habit: %{kind: kind}}) when kind != :interval, do: false

  defp only_completion?(%Completion{habit_id: habit_id}),
    do: Repo.aggregate(from(c in Completion, where: c.habit_id == ^habit_id), :count) == 1

  @doc """
  Works out how a habit is really going. Archived habits have statistics too.

  Returns the habit, its gaps with the latest first, their summary, and the day
  of the first completion. See `Liripip.Habits.Statistics` for what they mean.
  Returns `nil` if the habit does not exist, was never done, doesn't repeat, or
  belongs to someone else.
  """
  def get_statistics(%Scope{} = scope, id, today) do
    with %Habit{kind: kind} = habit when kind != :once <- scope |> habits_query() |> Repo.get(id),
         [{gaps, _periods, [_ | _] = days}] <- load_gaps([habit]) do
      %{
        habit: put_urgency(habit, today),
        gaps: Enum.reverse(gaps),
        summary: Statistics.summarize(gaps),
        first_completed_on: Enum.min(days, Date)
      }
    else
      _ -> nil
    end
  end

  # For each habit its gaps, archive periods and days of completion
  defp load_gaps(habits) do
    ids = Enum.map(habits, & &1.id)

    by_habit = fn schema ->
      from(r in schema, where: r.habit_id in ^ids) |> Repo.all() |> Enum.group_by(& &1.habit_id)
    end

    completions = by_habit.(Completion)
    intervals = by_habit.(PastInterval)
    periods = by_habit.(ArchivePeriod)

    for habit <- habits do
      days = Enum.map(Map.get(completions, habit.id, []), & &1.completed_on)
      periods = Map.get(periods, habit.id, [])
      gaps = Statistics.gaps(habit, days, Map.get(intervals, habit.id, []), periods)
      {gaps, periods, days}
    end
  end

  @months_in_overview 12

  @doc """
  Counts the completions of habits that repeat in each of the last twelve months,
  oldest first, as `{first_day_of_month, count}`. Includes archived habits.
  """
  def count_completions_by_month(%Scope{} = scope, today) do
    this_month = Date.beginning_of_month(today)
    months = for n <- (@months_in_overview - 1)..0//-1, do: Date.shift(this_month, month: -n)

    counts =
      from(c in Completion,
        join: h in assoc(c, :habit),
        where: h.user_id == ^scope.user.id and h.kind != :once,
        where: c.completed_on >= ^hd(months),
        group_by: selected_as(:month),
        select:
          {selected_as(type(fragment("date_trunc('month', ?)", c.completed_on), :date), :month),
           count()}
      )
      |> Repo.all()
      |> Map.new()

    for month <- months, do: {month, Map.get(counts, month, 0)}
  end

  @neglected_limit 5
  @neglected_min_gaps 3

  @doc """
  Lists up to five active habits that run late most often, the worst first.

  Returns `%{habit, late, total}`, where `total` counts gaps. The time since the
  last completion counts as a late gap once the habit is overdue. A habit needs
  three gaps, so that a single slip doesn't put it at the top.
  """
  def list_neglected_habits(%Scope{} = scope, today) do
    habits = scope |> list_habits(today) |> Enum.reject(&(&1.kind == :once))

    habits
    |> Enum.zip_with(load_gaps(habits), fn habit, {gaps, periods, _days} ->
      %{on_time: on_time, total: total} = Statistics.summarize(gaps)
      overdue = if overdue?(habit, periods, today), do: 1, else: 0
      %{habit: habit, late: total - on_time + overdue, total: total + overdue}
    end)
    |> Enum.filter(&(&1.late > 0 and &1.total >= @neglected_min_gaps))
    # Equal ones stay in the order of urgency
    |> Enum.sort_by(&{&1.late / &1.total, &1.late}, :desc)
    |> Enum.take(@neglected_limit)
  end

  defp overdue?(habit, periods, today) do
    habit.urgency.days_left < 0 and
      not Statistics.archived_between?(
        periods,
        habit.last_completed_on || habit.scheduled_on,
        today
      )
  end

  @doc """
  Lists the user's groups in the order they chose, with their numbers of habits.
  Finished one-off items don't count, unless they are archived.
  """
  def list_groups(%Scope{user: user} = scope) do
    completions = from c in Completion, where: c.habit_id == parent_as(:habit).id

    habits =
      from h in Habit,
        as: :habit,
        where: h.user_id == ^user.id,
        where: h.kind != :once or not is_nil(h.archived_at) or not exists(completions)

    from([g] in groups_query(scope),
      left_join: h in subquery(habits),
      on: h.group_id == g.id,
      group_by: g.id,
      select_merge: %{habit_count: count(h.id), archived_count: count(h.archived_at)}
    )
    |> Repo.all()
  end

  defp groups_query(scope) do
    from g in Group, where: g.user_id == ^scope.user.id, order_by: [g.position, g.id]
  end

  @doc """
  Divides habits by group, in the order of `groups`.

  Returns `{group, habits}` tuples, which keep the order of the habits. Groups
  without any are left out. The last one is for habits without a group and has
  `nil` as its group.
  """
  def divide_by_group(habits, groups) do
    known = MapSet.new(groups, & &1.id)
    # A group may have been added or deleted between loading the two lists
    by_group = Enum.group_by(habits, &if(&1.group_id in known, do: &1.group_id))

    for group <- groups ++ [nil], habits = by_group[group && group.id], do: {group, habits}
  end

  @doc """
  Creates a group after the existing ones.
  """
  def create_group(%Scope{} = scope, attrs), do: scope |> insert_group(attrs) |> tap_ok(scope)

  defp insert_group(scope, attrs) do
    last = Repo.aggregate(from(g in Group, where: g.user_id == ^scope.user.id), :max, :position)

    %Group{user_id: scope.user.id, position: (last || 0) + 1}
    |> Group.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  A changeset for the forms that add or rename a group.
  """
  def change_group(%Scope{} = scope, %Group{} = group, attrs \\ %{}) do
    authorize!(scope, group)
    Group.changeset(group, attrs)
  end

  @doc """
  Renames a group.
  """
  def rename_group(%Scope{} = scope, %Group{} = group, attrs) do
    authorize!(scope, group)

    group
    |> Group.changeset(attrs)
    |> Repo.update(stale_error_field: :name, stale_error_message: "This group was deleted.")
    |> tap_ok(scope)
  end

  @doc """
  Deletes a group. Its habits stay, without a group. Succeeds if it is already
  gone.
  """
  def delete_group(%Scope{} = scope, %Group{} = group) do
    authorize!(scope, group)
    group |> Repo.delete(allow_stale: true) |> tap_ok(scope)
  end

  @doc """
  Moves a group one place `:up` or `:down`, unless it is at that end already.

  Returns its new place, counting from 1, or `{:error, :not_found}` if it no
  longer exists.
  """
  def move_group(%Scope{} = scope, %Group{} = group, direction) when direction in [:up, :down] do
    authorize!(scope, group)

    Repo.transact(fn ->
      # Locked, so that two moves at the same time don't mix. Sorted only
      # afterwards, because Postgres sorts before it waits for a lock and would
      # return the order from before the other move.
      ids =
        from(g in Group,
          where: g.user_id == ^scope.user.id,
          order_by: g.id,
          select: {g.position, g.id},
          lock: "FOR NO KEY UPDATE"
        )
        |> Repo.all()
        |> Enum.sort()
        |> Enum.map(fn {_position, id} -> id end)

      if index = Enum.find_index(ids, &(&1 == group.id)) do
        new_index =
          if direction == :up, do: max(index - 1, 0), else: min(index + 1, length(ids) - 1)

        for {id, position} <- ids |> Enum.slide(index, new_index) |> Enum.with_index(1),
            do: Repo.update_all(from(g in Group, where: g.id == ^id), set: [position: position])

        {:ok, new_index + 1}
      else
        {:error, :not_found}
      end
    end)
    |> tap_ok(scope)
  end

  defp authorize!(%Scope{user: %{id: user_id}}, %{user_id: user_id}), do: :ok

  defp tap_ok(result, scope) do
    with {:ok, _} <- result, do: broadcast(scope)
    result
  end
end
