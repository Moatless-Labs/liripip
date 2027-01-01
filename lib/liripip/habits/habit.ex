defmodule Liripip.Habits.Habit do
  @moduledoc """
  Something to do again within an interval of the last time it was done.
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
    field :interval_count, :integer
    field :interval_unit, Ecto.Enum, values: [:day, :week, :month, :year]
    # Set while the habit is put away
    field :archived_at, :utc_datetime
    # The most recent completion and what follows from it, filled in by `Liripip.Habits`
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
      :interval_count,
      :interval_unit,
      :group_id,
      :new_group_name
    ])
    |> update_change(:name, &(&1 && String.trim(&1)))
    |> validate_required([:name, :interval_count, :interval_unit])
    |> validate_length(:name, max: 100)
    |> update_change(:description, &clean_description/1)
    |> validate_length(:description, max: 2000)
    |> validate_icon()
    |> validate_number(:interval_count, greater_than: 0, less_than: 1000)
    |> validate_new_group_name()
    # The database can't look for larger ids, or for very negative ones
    |> validate_number(:group_id,
      greater_than: 0,
      less_than: 2 ** 63,
      message: "This group was deleted."
    )
    |> foreign_key_constraint(:group_id, message: "This group was deleted.")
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
  A changeset for a new habit, which also needs the day it was last done.
  """
  def create_changeset(habit, attrs, today) do
    habit
    |> changeset(attrs)
    |> cast(attrs, [:last_completed_on])
    |> validate_required([:last_completed_on])
    |> Completion.validate_day(:last_completed_on, today)
  end
end
