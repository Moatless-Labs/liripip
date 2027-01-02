defmodule LiripipWeb.ReminderController do
  use LiripipWeb, :controller

  alias Liripip.Reminders
  alias LiripipWeb.ReminderLinks

  @doc """
  Turns off reminders for the "Unsubscribe" button of mail programs, which send
  this request themselves (RFC 8058). Nobody sees the answer.
  """
  def turn_off(conn, %{"token" => token}) do
    case ReminderLinks.verify_turn_off(token) do
      {:ok, user_id} ->
        :ok = Reminders.turn_off(user_id)
        text(conn, "Reminders are off.")

      {:error, _} ->
        conn |> put_status(:bad_request) |> text("This link doesn't work.")
    end
  end
end
