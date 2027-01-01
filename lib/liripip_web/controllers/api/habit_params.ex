defmodule LiripipWeb.API.HabitParams do
  @moduledoc """
  Reads what apps send about habits.
  """

  alias Liripip.Habits

  @fields ~w(name description icon interval_count interval_unit due_on group_id)
  @max_id 2 ** 63 - 1

  @doc """
  The fields of a habit that can be changed. Others are ignored.
  """
  def habit(params), do: Map.take(params, @fields)

  @doc """
  The fields for a new habit, which has a type and may say when it was last done.
  """
  def new_habit(params),
    do:
      params
      |> habit()
      |> rename(params, "type", "kind")
      |> rename(params, "last_done_on", "last_completed_on")

  @doc """
  The day of a completion, or `nil` for today.
  """
  def completion(%{"done_on" => _} = params), do: rename(%{}, params, "done_on", "completed_on")
  def completion(_params), do: nil

  defp rename(attrs, params, from, to) do
    case params do
      %{^from => value} -> Map.put(attrs, to, value)
      _ -> attrs
    end
  end

  @doc """
  Finds a habit of the user, also if it is archived or finished.
  """
  def fetch(scope, id) do
    with {:ok, id} <- id(id),
         %{} = habit <- Habits.get_any_habit(scope, id, Habits.today(scope)) do
      {:ok, habit}
    else
      _ -> {:error, :not_found}
    end
  end

  @doc """
  Finds a habit of the user that can be changed.
  """
  def fetch_active(scope, id) do
    with {:ok, habit} <- fetch(scope, id),
         do: if(habit.archived_at, do: {:error, :archived}, else: {:ok, habit})
  end

  defp id(id) when is_integer(id), do: {:ok, id}

  defp id(text) do
    case Integer.parse(text) do
      {id, ""} when id in 1..@max_id -> {:ok, id}
      _ -> :error
    end
  end
end
