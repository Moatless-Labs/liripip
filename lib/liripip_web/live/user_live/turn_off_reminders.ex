defmodule LiripipWeb.UserLive.TurnOffReminders do
  @moduledoc """
  Where the link for turning off reminders leads.

  It asks first, because mail programs and scanners open links by themselves.
  """
  use LiripipWeb, :live_view

  alias Liripip.Reminders
  alias LiripipWeb.ReminderLinks

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <div class="mx-auto max-w-sm space-y-4 text-center">
        <%= case @state do %>
          <% :ask -> %>
            <.header>Turn off reminders?</.header>
            <p>Liripip will no longer email you when habits are due.</p>
            <.button id="turn-off-reminders" variant="primary" phx-click="turn_off">
              Turn off reminders
            </.button>
          <% :off -> %>
            <div id="reminders-off" role="status">
              <.header>Reminders are off</.header>
              <p>You can turn them on again in your <.settings_link />.</p>
            </div>
          <% :invalid -> %>
            <div id="invalid-link" role="alert">
              <.header>This link doesn't work</.header>
              <p>
                Nothing has changed. Check that the whole link was copied, or turn
                reminders off in your <.settings_link />.
              </p>
            </div>
        <% end %>
      </div>
    </Layouts.app>
    """
  end

  defp settings_link(assigns) do
    ~H"""
    <.link navigate={~p"/users/settings"} class="underline">settings</.link>
    """
  end

  @impl true
  def mount(%{"token" => token}, _session, socket) do
    case ReminderLinks.verify_turn_off(token) do
      {:ok, user_id} -> {:ok, assign(socket, state: :ask, user_id: user_id)}
      {:error, _} -> {:ok, assign(socket, state: :invalid, user_id: nil)}
    end
  end

  @impl true
  def handle_event("turn_off", _params, %{assigns: %{user_id: user_id}} = socket)
      when user_id != nil do
    :ok = Reminders.turn_off(user_id)
    {:noreply, assign(socket, state: :off)}
  end
end
