defmodule Liripip.Habits.Habit do
  @moduledoc """
  Something to keep up with. Its `kind` says when it is due:

    * `:interval` - an interval after the last time it was done
    * `:schedule` - on dates that follow the calendar, see `Liripip.Habits.Schedule`
    * `:once` - on a day that was chosen. It is finished once it has a completion
  """
  use Ecto.Schema
  import Ecto.Changeset

  alias Liripip.Habits.{Completion, Icon, Schedule}

  @interval_fields [:interval_count, :interval_unit]
  @schedule_fields [:schedule, :on_weekday, :on_day, :on_week, :on_month]
  @timing_fields [:kind, :scheduled_on] ++ @interval_fields ++ @schedule_fields

  schema "habits" do
    field :name, :string
    # Plain text, or nil
    field :description, :string
    # A name that `Liripip.Habits.Icon` knows, or did when it was chosen
    field :icon, :string
    field :kind, Ecto.Enum, values: [:interval, :schedule, :once], default: :interval
    # Only for `:interval`
    field :interval_count, :integer
    field :interval_unit, Ecto.Enum, values: [:day, :week, :month, :year]
    # Only for `:schedule`, which uses some of the others
    field :schedule, Ecto.Enum, values: [:weekly, :monthly, :monthly_weekday, :yearly]
    field :on_weekday, :integer
    field :on_day, :integer
    field :on_week, :integer
    field :on_month, :integer
    # When the schedule was chosen. Dates before that aren't due.
    field :scheduled_on, :date
    # Only for `:once`. Its color counts from the day it was added.
    field :due_on, :date
    field :added_on, :date
    # Set while the habit is put away
    field :archived_at, :utc_datetime
    # The most recent completion, if any, and what follows from it, filled in by `Liripip.Habits`
    field :last_completed_on, :date, virtual: true
    field :urgency, :any, virtual: true

    # Puts the habit in a group that is created along with it
    field :new_group_name, :string, virtual: true

    belongs_to :user, Liripip.Accounts.User
    belongs_to :group, Liripip.Habits.Group
    has_many :completions, Liripip.Habits.Completion

    timestamps(type: :utc_datetime)
  end

  @doc """
  The fields that say when a habit that repeats is due.
  """
  def timing_fields, do: @timing_fields

  @doc false
  def changeset(habit, attrs) do
    habit
    |> cast_kind(attrs)
    |> cast(attrs, [
      :name,
      :description,
      :icon,
      :group_id,
      :new_group_name
    ])
    |> update_change(:name, &(&1 && String.trim(&1)))
    |> validate_required([:name])
    |> validate_length(:name, max: 100)
    |> update_change(:description, &clean_description/1)
    |> validate_length(:description, max: 2000)
    |> validate_icon()
    |> cast_due(attrs)
    |> validate_new_group_name()
    # The database can't look for larger ids, or for very negative ones
    |> validate_number(:group_id,
      greater_than: 0,
      less_than: 2 ** 63,
      message: "This group was deleted."
    )
    |> foreign_key_constraint(:group_id, message: "This group was deleted.")
  end

  # What repeats can do so in another way, but something to do once stays that
  defp cast_kind(habit, attrs) do
    changeset = habit |> cast(attrs, [:kind]) |> validate_required([:kind])

    with %{data: %{id: id, kind: old}, changes: %{kind: new}} when not is_nil(id) <- changeset,
         true <- :once in [old, new] do
      changeset |> delete_change(:kind) |> add_error(:kind, "can't be changed to or from once")
    else
      _ -> changeset
    end
  end

  # Fields of other kinds are ignored, and emptied when the kind changes
  defp cast_due(changeset, attrs) do
    case get_field(changeset, :kind) do
      :once ->
        changeset
        |> cast(attrs, [:due_on])
        |> validate_required([:due_on])
        |> validate_due_on()

      :schedule ->
        changeset
        |> empty(@interval_fields)
        |> cast(attrs, [:schedule])
        |> validate_required([:schedule])
        |> cast_schedule(attrs)

      _ ->
        changeset
        |> empty([:scheduled_on | @schedule_fields])
        |> cast(attrs, @interval_fields)
        |> validate_required(@interval_fields)
        |> validate_number(:interval_count, greater_than: 0, less_than: 1000)
    end
  end

  defp cast_schedule(changeset, attrs) do
    fields = changeset |> get_field(:schedule) |> Schedule.fields()

    changeset
    |> empty(@schedule_fields -- [:schedule | fields])
    |> cast(attrs, fields)
    |> validate_required(fields)
    |> validate_inclusion(:on_weekday, 1..7)
    |> validate_inclusion(:on_day, 1..31)
    |> validate_inclusion(:on_week, 1..5)
    |> validate_inclusion(:on_month, 1..12)
    |> validate_day_exists()
  end

  # February 29 does, and is the 28th in other years
  defp validate_day_exists(%{valid?: true} = changeset) do
    with month when is_integer(month) <- get_field(changeset, :on_month),
         false <- get_field(changeset, :on_day) <= Date.days_in_month(Date.new!(2024, month, 1)) do
      add_error(changeset, :on_day, "doesn't exist in this month")
    else
      _ -> changeset
    end
  end

  defp validate_day_exists(changeset), do: changeset

  defp empty(changeset, fields), do: change(changeset, Map.new(fields, &{&1, nil}))

  @doc """
  Starts a schedule on the given day if it is new or was changed.
  """
  def start_schedule(changeset, today) do
    if get_field(changeset, :kind) == :schedule and
         Enum.any?([:kind | @schedule_fields], &is_map_key(changeset.changes, &1)),
       do: put_change(changeset, :scheduled_on, today),
       else: changeset
  end

  defp validate_due_on(changeset) do
    added_on = get_field(changeset, :added_on)

    validate_change(changeset, :due_on, fn :due_on, date ->
      cond do
        # The database can't store all later ones
        date.year > 9999 -> [due_on: "is invalid"]
        not Date.before?(date, added_on) -> []
        changeset.data.id -> [due_on: "can't be before the day it was added"]
        true -> [due_on: "can't be in the past"]
      end
    end)
  end

  defp clean_description(nil), do: nil

  # Forms send two characters for a line break, which would count twice
  defp clean_description(text), do: text |> String.replace("\r\n", "\n") |> String.trim()

  # Only looks at a new icon, so a habit whose icon was dropped can be edited
  defp validate_icon(changeset) do
    with name when is_binary(name) <- get_change(changeset, :icon) do
      case Icon.current_name(name) do
        nil -> add_error(changeset, :icon, "is not a known icon")
        current -> put_change(changeset, :icon, current)
      end
    else
      _ -> changeset
    end
  end

  # Sending the field at all means that a new group is wanted
  defp validate_new_group_name(%{params: %{"new_group_name" => _}} = changeset),
    do: validate_required(changeset, [:new_group_name])

  defp validate_new_group_name(changeset), do: changeset

  @doc """
  A changeset for a new habit. One with an interval also needs the day it was
  last done.
  """
  def create_changeset(habit, attrs, today) do
    changeset = habit |> cast(attrs, [:kind]) |> validate_required([:kind])

    case get_field(changeset, :kind) do
      :once ->
        changeset |> put_change(:added_on, today) |> changeset(attrs)

      :schedule ->
        changeset(changeset, attrs)

      _ ->
        changeset |> changeset(attrs) |> cast_last_completed_on(attrs, today)
    end
  end

  @doc """
  Adds the day that the interval of a habit counts from.
  """
  def cast_last_completed_on(changeset, attrs, today) do
    changeset
    |> cast(attrs, [:last_completed_on])
    |> validate_required([:last_completed_on])
    |> Completion.validate_day(:last_completed_on, today)
  end
end
