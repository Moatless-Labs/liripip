defmodule LiripipWeb.API.FallbackController do
  @moduledoc """
  Turns the errors of the contexts into responses.
  """
  use LiripipWeb, :controller

  alias LiripipWeb.Wait

  def call(conn, {:error, %Ecto.Changeset{} = changeset}) do
    errors =
      Ecto.Changeset.traverse_errors(changeset, &LiripipWeb.CoreComponents.translate_error/1)

    conn |> put_status(:unprocessable_entity) |> json(%{errors: errors})
  end

  def call(conn, {:error, {:rate_limited, seconds}}) do
    conn
    |> put_resp_header("retry-after", to_string(seconds))
    |> respond(:too_many_requests, "Too many attempts. Try again in #{Wait.in_words(seconds)}.")
  end

  def call(conn, {:error, :invalid_credentials}),
    do: respond(conn, :unauthorized, "Invalid email or password")

  def call(conn, {:error, :not_found}), do: respond(conn, :not_found, "Not Found")

  defp respond(conn, status, detail),
    do: conn |> put_status(status) |> json(%{errors: %{detail: detail}})
end
