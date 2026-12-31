defmodule LiripipWeb.UserLive.ResetPassword do
  use LiripipWeb, :live_view

  alias Liripip.Accounts
  alias LiripipWeb.UserAuth

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <div class="mx-auto max-w-sm space-y-4">
        <.header>Choose a new password</.header>

        <.form for={@form} id="reset_password_form" phx-submit="save" phx-change="validate">
          <.input
            field={@form[:password]}
            type="password"
            label="New password (at least 12 characters)"
            autocomplete="new-password"
            required
            phx-mounted={JS.focus()}
          />
          <.input
            field={@form[:password_confirmation]}
            type="password"
            label="Confirm new password"
            autocomplete="new-password"
            required
          />
          <.button class="btn btn-primary w-full" phx-disable-with="Saving...">
            Save password
          </.button>
        </.form>
      </div>
    </Layouts.app>
    """
  end

  @impl true
  def mount(%{"token" => token}, _session, socket) do
    if user = Accounts.get_user_by_reset_password_token(token) do
      changeset = Accounts.change_user_password(user, %{}, hash_password: false)
      {:ok, assign(socket, token: token, user: user, form: to_form(changeset))}
    else
      {:ok, reject_token(socket)}
    end
  end

  @impl true
  def handle_event("validate", %{"user" => params}, socket) do
    changeset =
      Accounts.change_user_password(socket.assigns.user, params, hash_password: false)

    {:noreply, assign(socket, form: to_form(changeset, action: :validate))}
  end

  def handle_event("save", %{"user" => params}, socket) do
    # Checked again because the page may have been open since the token expired.
    with %{} = user <- Accounts.get_user_by_reset_password_token(socket.assigns.token),
         {:ok, {_user, expired_tokens}} <- Accounts.update_user_password(user, params) do
      UserAuth.disconnect_sessions(expired_tokens)

      {:noreply,
       socket
       |> put_flash(:info, "Password saved. Log in with your new password.")
       |> push_navigate(to: ~p"/users/log-in")}
    else
      nil -> {:noreply, reject_token(socket)}
      {:error, changeset} -> {:noreply, assign(socket, form: to_form(changeset))}
    end
  end

  defp reject_token(socket) do
    socket
    |> put_flash(:error, "That reset link is invalid or has expired. Request a new one.")
    |> push_navigate(to: ~p"/users/reset-password")
  end
end
