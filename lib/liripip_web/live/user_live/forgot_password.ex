defmodule LiripipWeb.UserLive.ForgotPassword do
  use LiripipWeb, :live_view

  alias Liripip.Accounts

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <div class="mx-auto max-w-sm space-y-4">
        <.header>
          Forgot your password?
          <:subtitle :if={@mail_enabled}>
            Enter your email and we'll send you a link to choose a new one.
          </:subtitle>
        </.header>

        <.form :if={@mail_enabled} for={@form} id="forgot_password_form" phx-submit="send">
          <.input
            field={@form[:email]}
            type="email"
            label="Email"
            autocomplete="username"
            spellcheck="false"
            required
            phx-mounted={JS.focus()}
          />
          <.button class="btn btn-primary w-full" phx-disable-with="Sending...">
            Send reset link
          </.button>
        </.form>

        <p :if={!@mail_enabled} id="reset-by-admin">
          This site doesn't send email. Ask whoever runs it to reset your password.
        </p>

        <p class="text-sm">
          <.link navigate={~p"/users/log-in"} class="underline">Back to log in</.link>
        </p>
      </div>
    </Layouts.app>
    """
  end

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     assign(socket,
       form: to_form(%{"email" => nil}, as: "user"),
       mail_enabled: Accounts.mail_enabled?()
     )}
  end

  @impl true
  def handle_event("send", %{"user" => %{"email" => email}}, socket) do
    user = Accounts.mail_enabled?() && Accounts.get_user_by_email(email)

    if user do
      # Sent in the background so that neither the response time nor a mail
      # failure reveals whether the address has an account.
      Task.Supervisor.start_child(Liripip.TaskSupervisor, fn ->
        Accounts.deliver_user_reset_password_instructions(
          user,
          &url(~p"/users/reset-password/#{&1}")
        )
      end)
    end

    {:noreply,
     socket
     |> put_flash(:info, "If that email has an account, a reset link is on its way.")
     |> push_navigate(to: ~p"/users/log-in")}
  end
end
