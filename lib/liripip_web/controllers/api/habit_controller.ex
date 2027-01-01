defmodule LiripipWeb.API.HabitController do
  use LiripipWeb, :controller

  alias Liripip.Habits
  alias LiripipWeb.API.HabitParams

  action_fallback LiripipWeb.API.FallbackController

  @sorts ~w(urgency due_date name last_done)

  def index(conn, params) do
    scope = conn.assigns.current_scope
    today = Habits.today(scope)
    sort = Habits.get_sort(scope)

    habits =
      cond do
        params["archived"] == "true" -> Habits.list_archived_habits(scope)
        params["done"] == "true" -> Habits.list_done_habits(scope)
        true -> Habits.list_habits(scope, today, sort)
      end

    render(conn, :index, habits: habits, today: today, sort: sort)
  end

  def show(conn, %{"id" => id}) do
    with {:ok, habit} <- HabitParams.fetch(conn.assigns.current_scope, id),
         do: render(conn, :show, habit: habit)
  end

  def create(conn, params) do
    scope = conn.assigns.current_scope

    with {:ok, habit} <- Habits.create_habit(scope, HabitParams.new_habit(params)),
         {:ok, habit} <- HabitParams.fetch(scope, habit.id) do
      conn
      |> put_status(:created)
      |> put_resp_header("location", ~p"/api/v1/habits/#{habit}")
      |> render(:show, habit: habit)
    end
  end

  def update(conn, %{"id" => id} = params) do
    scope = conn.assigns.current_scope

    with {:ok, habit} <- HabitParams.fetch_active(scope, id),
         {:ok, _} <- Habits.update_habit(scope, habit, HabitParams.habit(params)),
         do: show(conn, %{"id" => id})
  end

  def delete(conn, %{"id" => id}) do
    scope = conn.assigns.current_scope

    with {:ok, habit} <- HabitParams.fetch(scope, id),
         {:ok, _} <- Habits.delete_habit(scope, habit),
         do: send_resp(conn, :no_content, "")
  end

  def archive(conn, %{"id" => id}), do: change(conn, id, &Habits.archive_habit/2)
  def restore(conn, %{"id" => id}), do: change(conn, id, &Habits.restore_habit/2)

  defp change(conn, id, change) do
    scope = conn.assigns.current_scope

    with {:ok, habit} <- HabitParams.fetch(scope, id),
         {:ok, _} <- change.(scope, habit),
         do: show(conn, %{"id" => id})
  end

  def sort(conn, %{"sort" => sort}) when sort in @sorts do
    {:ok, sort} = Habits.put_sort(conn.assigns.current_scope, sort)
    json(conn, %{data: %{sort: sort}})
  end

  # The website falls back to urgency, but an app should hear about its mistake
  def sort(conn, _params) do
    conn
    |> put_status(:unprocessable_entity)
    |> json(%{errors: %{sort: ["must be one of: #{Enum.join(@sorts, ", ")}"]}})
  end
end
