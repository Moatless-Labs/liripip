defmodule LiripipWeb.API.CompletionController do
  @moduledoc """
  Both actions can be repeated, for apps that don't know if a request arrived.
  They answer with the habit, whose due date they change.
  """
  use LiripipWeb, :controller

  alias Liripip.Habits
  alias LiripipWeb.API.{HabitJSON, HabitParams}

  plug :put_view, json: HabitJSON
  action_fallback LiripipWeb.API.FallbackController

  def create(conn, %{"id" => id} = params) do
    scope = conn.assigns.current_scope

    with {:ok, habit} <- HabitParams.fetch_active(scope, id),
         {:ok, status} <- complete(scope, habit, HabitParams.completion(params)),
         do: respond(conn, status, id)
  end

  defp complete(scope, habit, attrs) do
    case Habits.complete_habit(scope, habit, attrs) do
      {:ok, _} ->
        {:ok, :created}

      {:error, %Ecto.Changeset{} = changeset} ->
        if Habits.already_recorded?(changeset), do: {:ok, :ok}, else: {:error, changeset}

      error ->
        error
    end
  end

  def delete(conn, %{"id" => id, "date" => date}) do
    scope = conn.assigns.current_scope

    with {:ok, habit} <- HabitParams.fetch_active(scope, id),
         {:ok, date} <- date(date),
         :ok <- Habits.delete_completion_on(scope, habit, date),
         do: respond(conn, :ok, id)
  end

  # The database can't look for all earlier years
  defp date(text) do
    case Date.from_iso8601(text) do
      {:ok, %{year: year} = date} when year > 0 -> {:ok, date}
      _ -> {:error, :not_found}
    end
  end

  defp respond(conn, status, id) do
    with {:ok, habit} <- HabitParams.fetch(conn.assigns.current_scope, id),
         do: conn |> put_status(status) |> render(:show, habit: habit)
  end
end
