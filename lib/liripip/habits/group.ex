defmodule Liripip.Habits.Group do
  @moduledoc """
  A named section of someone's habits, such as Kitchen or Health.
  """
  use Ecto.Schema
  import Ecto.Changeset

  schema "groups" do
    field :name, :string
    # Where it goes among the user's groups, lowest first
    field :position, :integer
    # Filled in by `Liripip.Habits.list_groups/1`. All habits, and how many of
    # them are archived.
    field :habit_count, :integer, virtual: true
    field :archived_count, :integer, virtual: true

    belongs_to :user, Liripip.Accounts.User

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(group, attrs) do
    group
    |> cast(attrs, [:name])
    |> update_change(:name, &(&1 && String.trim(&1)))
    |> validate_required([:name])
    |> validate_length(:name, max: 50)
    |> unique_constraint(:name,
      name: :groups_user_id_name_index,
      message: "You already have a group with this name."
    )
  end
end
