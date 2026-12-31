defmodule LiripipWeb.UserLive.ConfirmEmail do
  @moduledoc """
  Where the link in the confirmation email leads.

  It works without logging in, since people may open their mail on another
  device, and doesn't log anyone in either.
  """
  use LiripipWeb, :live_view

  alias Liripip.Accounts

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <.header>Confirming your email address...</.header>
    </Layouts.app>
    """
  end

  @impl true
  def mount(%{"token" => token}, _session, socket) do
    # Only in a real browser. Mail scanners fetch links to check them, which
    # would otherwise confirm addresses that nobody has looked at.
    if connected?(socket), do: {:ok, confirm(socket, token)}, else: {:ok, socket}
  end

  defp confirm(socket, token) do
    socket =
      case Accounts.confirm_user(token) do
        {:ok, _user} -> put_flash(socket, :info, "Email address confirmed.")
        {:error, _} -> put_flash(socket, :error, "This link is invalid or has expired.")
      end

    redirect(socket, to: if(socket.assigns.current_scope, do: ~p"/", else: ~p"/users/log-in"))
  end
end
