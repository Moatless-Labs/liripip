defmodule LiripipWeb.UserConfirmationController do
  use LiripipWeb, :controller

  alias Liripip.Accounts
  alias LiripipWeb.Wait

  @doc """
  Sends another confirmation link to the person who is logged in.
  """
  def create(conn, _params) do
    user = conn.assigns.current_scope.user

    {kind, message} =
      case Accounts.request_confirmation(user, &url(~p"/users/confirm-email/#{&1}")) do
        :ok ->
          {:info, "A new link is on its way to #{user.email}."}

        {:error, :not_needed} ->
          {:info, "Your email address doesn't need confirming."}

        {:error, {:rate_limited, seconds}} ->
          {:error, "Too many links were sent. Try again in #{Wait.in_words(seconds)}."}

        {:error, :not_sent} ->
          {:error, "The email couldn't be sent. Try again later."}
      end

    conn |> put_flash(kind, message) |> redirect(to: ~p"/")
  end
end
