defmodule LiripipWeb.UserSessionHTML do
  use LiripipWeb, :html

  @doc """
  Shown in place of logging in after too many failed attempts.
  """
  def too_many_attempts(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <div id="too-many-attempts" class="mx-auto max-w-sm space-y-4">
        <.header>
          Too many attempts
          <:subtitle>Try again in {@wait}.</:subtitle>
        </.header>
        <p class="text-sm">
          <.link navigate={~p"/users/log-in"} class="underline">Back to log in</.link>
        </p>
      </div>
    </Layouts.app>
    """
  end
end
