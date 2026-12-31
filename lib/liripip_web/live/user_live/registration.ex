defmodule LiripipWeb.UserLive.Registration do
  use LiripipWeb, :live_view

  alias Liripip.Accounts
  alias Liripip.Accounts.User
  alias LiripipWeb.{Visitor, Wait}

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <div class="mx-auto max-w-sm">
        <div class="text-center">
          <.header>
            Register for an account
            <:subtitle>
              Already registered?
              <.link navigate={~p"/users/log-in"} class="font-bold underline">
                Log in
              </.link>
              to your account now.
            </:subtitle>
          </.header>
        </div>

        <.form
          for={@form}
          id="registration_form"
          action={~p"/users/log-in?_action=registered"}
          method="post"
          phx-submit="save"
          phx-change="validate"
          phx-trigger-action={@trigger_submit}
        >
          <.input
            field={@form[:email]}
            type="email"
            label="Email"
            autocomplete="username"
            spellcheck="false"
            required
            phx-mounted={JS.focus()}
          />
          <.input
            field={@form[:password]}
            type="password"
            label="Password (at least 12 characters)"
            autocomplete="new-password"
            spellcheck="false"
            required
          />

          <.button phx-disable-with="Creating account..." class="btn btn-primary w-full">
            Create an account
          </.button>
        </.form>
      </div>
    </Layouts.app>
    """
  end

  @impl true
  def mount(_params, _session, %{assigns: %{current_scope: %{user: user}}} = socket)
      when not is_nil(user) do
    {:ok, redirect(socket, to: LiripipWeb.UserAuth.signed_in_path(socket))}
  end

  def mount(_params, _session, socket) do
    if Accounts.signup_enabled?(), do: mount_form(socket), else: {:ok, reject_signup(socket)}
  end

  defp reject_signup(socket) do
    socket
    |> put_flash(:error, "Signup is closed on this site. Ask whoever runs it for an account.")
    |> push_navigate(to: ~p"/users/log-in")
  end

  defp mount_form(socket) do
    changeset = Accounts.change_user_registration(%User{})

    timezone = get_connect_params(socket)["timezone"]

    {:ok,
     socket
     |> assign(trigger_submit: false, timezone: timezone, visitor: Visitor.id(socket))
     |> assign_form(changeset)}
  end

  @impl true
  def handle_event("save", %{"user" => user_params}, socket) do
    %{timezone: timezone, visitor: visitor} = socket.assigns

    confirm_url_fun = &url(~p"/users/confirm-email/#{&1}")

    case Accounts.register_user(user_params, timezone, visitor, confirm_url_fun) do
      {:ok, _user} ->
        # A LiveView cannot write the session cookie, so the browser submits
        # the same credentials to the session controller to finish logging in.
        changeset = Accounts.change_user_registration(%User{}, user_params)
        {:noreply, socket |> assign(:trigger_submit, true) |> assign_form(changeset)}

      {:error, :signup_disabled} ->
        {:noreply, reject_signup(socket)}

      {:error, {:rate_limited, seconds}} ->
        message =
          "Too many signups from your network. Try again in #{Wait.in_words(seconds)}."

        {:noreply, put_flash(socket, :error, message)}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign_form(socket, changeset)}
    end
  end

  def handle_event("validate", %{"user" => user_params}, socket) do
    changeset = Accounts.change_user_registration(%User{}, user_params)
    {:noreply, assign_form(socket, Map.put(changeset, :action, :validate))}
  end

  defp assign_form(socket, %Ecto.Changeset{} = changeset) do
    form = to_form(changeset, as: "user")
    assign(socket, form: form)
  end
end
