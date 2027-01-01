defmodule Liripip.Habits.Habit do
  @moduledoc """
  Something to keep up with. Its `kind` says when it is due:

    * `:interval` - an interval after the last time it was done
    * `:once` - on a day that was chosen. It is finished once it has a completion
  """
  use Ecto.Schema
  import Ecto.Changeset

  alias Liripip.Habits.{Completion, Icon}

  schema "habits" do
    field :name, :string
    # Plain text, or nil
    field :description, :string
    # A name that `Liripip.Habits.Icon` knows, or did when it was chosen
    field :icon, :string
    field :kind, Ecto.Enum, values: [:interval, :once], default: :interval
    # Only for `:interval`
    field :interval_count, :integer
    field :interval_unit, Ecto.Enum, values: [:day, :week, :month, :year]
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

  @doc false
  def changeset(habit, attrs) do
    habit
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

  # Fields of the other kind are ignored
  defp cast_due(changeset, attrs) do
    case get_field(changeset, :kind) do
      :once ->
        changeset
        |> cast(attrs, [:due_on])
        |> validate_required([:due_on])
        |> validate_due_on()

      _ ->
        changeset
        |> cast(attrs, [:interval_count, :interval_unit])
        |> validate_required([:interval_count, :interval_unit])
        |> validate_number(:interval_count, greater_than: 0, less_than: 1000)
    end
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
  A changeset for a new habit, whose kind can't be changed later. If it repeats,
  it also needs the day it was last done.
  """
  def create_changeset(habit, attrs, today) do
    changeset = habit |> cast(attrs, [:kind]) |> validate_required([:kind])

    case get_field(changeset, :kind) do
      :once ->
        changeset |> put_change(:added_on, today) |> changeset(attrs)

      _ ->
        changeset
        |> changeset(attrs)
        |> cast(attrs, [:last_completed_on])
        |> validate_required([:last_completed_on])
        |> Completion.validate_day(:last_completed_on, today)
    end
  end
end
