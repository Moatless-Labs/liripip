defmodule LiripipWeb.API.FallbackController do
  @moduledoc """
  Turns the errors of the contexts into responses.
  """
  use LiripipWeb, :controller

  alias LiripipWeb.Wait

  # What the API calls some of the fields, see `LiripipWeb.API.HabitJSON`
  @names %{kind: :type, last_completed_on: :last_done_on, completed_on: :done_on}

  def call(conn, {:error, %Ecto.Changeset{} = changeset}) do
    errors =
      changeset
      |> Ecto.Changeset.traverse_errors(&LiripipWeb.CoreComponents.translate_error/1)
      |> Map.new(fn {field, messages} -> {Map.get(@names, field, field), messages} end)

    conn |> put_status(:unprocessable_entity) |> json(%{errors: errors})
  end

  def call(conn, {:error, {:rate_limited, seconds}}) do
    conn
    |> put_resp_header("retry-after", to_string(seconds))
    |> respond(:too_many_requests, "Too many attempts. Try again in #{Wait.in_words(seconds)}.")
  end

  def call(conn, {:error, :invalid_credentials}),
    do: respond(conn, :unauthorized, "Invalid email or password")

  def call(conn, {:error, :archived}),
    do: respond(conn, :conflict, "This habit is archived. Restore it first.")

  def call(conn, {:error, :only_completion}),
    do: respond(conn, :conflict, "The only completion of a habit can't be removed.")

  def call(conn, {:error, :already_done}),
    do: respond(conn, :conflict, "This was already done on another day.")

  def call(conn, {:error, :not_found}), do: respond(conn, :not_found, "Not Found")

  defp respond(conn, status, detail),
    do: conn |> put_status(status) |> json(%{errors: %{detail: detail}})
end
