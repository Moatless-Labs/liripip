defmodule LiripipWeb.UserLive.Settings do
  use LiripipWeb, :live_view

  on_mount {LiripipWeb.UserAuth, :require_sudo_mode}

  alias Liripip.{Accounts, Habits, Reminders}
  alias LiripipWeb.HabitLive.Format
  alias LiripipWeb.Wait

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <div class="text-center">
        <.header>
          Account Settings
          <:subtitle>Change your timezone, reminders, email address or password</:subtitle>
        </.header>
      </div>

      <.form for={@timezone_form} id="timezone_form" phx-submit="update_timezone">
        <.input
          field={@timezone_form[:timezone]}
          type="text"
          label="Timezone"
          list="timezones"
          autocomplete="off"
          spellcheck="false"
          required
        />
        <datalist id="timezones" phx-hook=".Timezones" phx-update="ignore"></datalist>
        <script :type={Phoenix.LiveView.ColocatedHook} name=".Timezones">
          export default {
            mounted() {
              for (const zone of Intl.supportedValuesOf("timeZone")) {
                this.el.append(new Option(zone, zone))
              }
            },
          }
        </script>
        <.button variant="primary" phx-disable-with="Saving...">Save timezone</.button>
      </.form>

      <%= if @mail_enabled do %>
        <div class="divider" />

        <.form
          :if={@reminders_available}
          for={@reminder_form}
          id="reminder_form"
          phx-submit="update_reminder"
        >
          <.input
            field={@reminder_form[:enabled]}
            type="checkbox"
            label="Email me when habits are due"
          />
          <.input
            field={@reminder_form[:hour]}
            type="select"
            label="Time"
            options={for hour <- 0..23, do: {Format.hour(hour), hour}}
          />
          <p class="mb-2 text-sm">
            One email a day, in your timezone, and only when something is due or overdue.
          </p>
          <.button variant="primary" phx-disable-with="Saving...">Save reminders</.button>
        </.form>

        <p :if={!@reminders_available} id="reminders-unconfirmed">
          To get an email when habits are due, confirm your email address first.
        </p>
      <% end %>

      <div class="divider" />

      <.form for={@email_form} id="email_form" phx-submit="update_email" phx-change="validate_email">
        <.input
          field={@email_form[:email]}
          type="email"
          label="Email"
          autocomplete="username"
          spellcheck="false"
          required
        />
        <.button variant="primary" phx-disable-with="Changing...">Change Email</.button>
      </.form>

      <div class="divider" />

      <.form
        for={@password_form}
        id="password_form"
        action={~p"/users/update-password"}
        method="post"
        phx-change="validate_password"
        phx-submit="update_password"
        phx-trigger-action={@trigger_submit}
      >
        <input
          name={@password_form[:email].name}
          type="hidden"
          id="hidden_user_email"
          spellcheck="false"
          value={@current_email}
        />
        <.input
          field={@password_form[:password]}
          type="password"
          label="New password"
          autocomplete="new-password"
          spellcheck="false"
          required
        />
        <.input
          field={@password_form[:password_confirmation]}
          type="password"
          label="Confirm new password"
          autocomplete="new-password"
          spellcheck="false"
        />
        <.button variant="primary" phx-disable-with="Saving...">
          Save Password
        </.button>
      </.form>

      <section :if={@devices != []} id="devices" aria-labelledby="devices-title">
        <div class="divider" />
        <h2 id="devices-title" class="text-xl font-bold">Logged-in apps</h2>
        <p>
          Apps are logged out after 90 days without use, and when you change your password.
        </p>
        <ul class="mt-2 divide-y divide-base-300">
          <li
            :for={device <- @devices}
            id={"device-#{device.id}"}
            class="flex flex-wrap items-center justify-between gap-x-5 py-2"
          >
            <div>
              <p class="font-bold wrap-anywhere">{device.device_name}</p>
              <p>Last used {last_used(device, @current_scope)}</p>
            </div>
            <button
              type="button"
              class="cursor-pointer text-error underline"
              phx-click={JS.push("log_out_device", value: %{id: device.id})}
              aria-label={"Log out #{device.device_name}"}
              data-confirm={"Log out \u201C#{device.device_name}\u201D?"}
            >
              Log out
            </button>
          </li>
        </ul>
      </section>
    </Layouts.app>
    """
  end

  defp last_used(device, scope) do
    day = Habits.local_date(device.last_used_at, scope)
    scope |> Habits.today() |> Date.diff(day) |> max(0) |> Format.days_ago()
  end

  defp reminder_saved(%{enabled: false}), do: "Reminders are off."

  defp reminder_saved(%{hour: hour}),
    do: "Reminders are on. You'll get an email at #{Format.hour(hour)} when something is due."

  @impl true
  def mount(%{"token" => token}, _session, socket) do
    socket =
      case Accounts.update_user_email(socket.assigns.current_scope.user, token) do
        {:ok, _user} ->
          put_flash(socket, :info, "Email changed successfully.")

        {:error, _} ->
          put_flash(socket, :error, "Email change link is invalid or it has expired.")
      end

    {:ok, push_navigate(socket, to: ~p"/users/settings")}
  end

  def mount(_params, _session, socket) do
    user = socket.assigns.current_scope.user
    email_changeset = Accounts.change_user_email(user, %{}, validate_unique: false)
    password_changeset = Accounts.change_user_password(user, %{}, hash_password: false)

    socket =
      socket
      |> assign(:current_email, user.email)
      |> assign(:devices, Accounts.list_devices(user))
      |> assign(:timezone_form, to_form(Accounts.change_user_timezone(user)))
      |> assign(:mail_enabled, Accounts.mail_enabled?())
      |> assign(:reminders_available, Reminders.available?(user))
      |> assign(:reminder_form, reminder_form(socket.assigns.current_scope))
      |> assign(:email_form, to_form(email_changeset))
      |> assign(:password_form, to_form(password_changeset))
      |> assign(:trigger_submit, false)

    {:ok, socket}
  end

  defp reminder_form(scope),
    do: scope |> Reminders.get_reminder() |> Reminders.change_reminder() |> to_form()

  @impl true
  def handle_event("update_timezone", %{"user" => params}, socket) do
    case Accounts.update_user_timezone(socket.assigns.current_scope.user, params) do
      {:ok, _user} ->
        {:noreply,
         socket
         |> put_flash(:info, "Timezone saved.")
         |> push_navigate(to: ~p"/users/settings")}

      {:error, changeset} ->
        {:noreply, assign(socket, :timezone_form, to_form(changeset))}
    end
  end

  def handle_event("update_reminder", %{"reminder" => params}, socket) do
    socket = clear_flash(socket)

    case Reminders.save_reminder(socket.assigns.current_scope, params) do
      {:ok, reminder} ->
        {:noreply,
         socket
         |> put_flash(:info, reminder_saved(reminder))
         |> assign(:reminder_form, reminder |> Reminders.change_reminder() |> to_form())}

      {:error, :unavailable} ->
        {:noreply, put_flash(socket, :error, "Confirm your email address first.")}

      {:error, changeset} ->
        {:noreply, assign(socket, :reminder_form, to_form(changeset))}
    end
  end

  def handle_event("log_out_device", %{"id" => id}, socket) do
    user = socket.assigns.current_scope.user
    :ok = Accounts.log_out_device(user, id)
    {:noreply, assign(socket, devices: Accounts.list_devices(user))}
  end

  def handle_event("validate_email", params, socket) do
    %{"user" => user_params} = params

    email_form =
      socket.assigns.current_scope.user
      |> Accounts.change_user_email(user_params, validate_unique: false)
      |> Map.put(:action, :validate)
      |> to_form()

    {:noreply, assign(socket, email_form: email_form)}
  end

  def handle_event("update_email", params, socket) do
    %{"user" => user_params} = params
    user = socket.assigns.current_scope.user
    true = Accounts.sudo_mode?(user)

    url_fun = &url(~p"/users/settings/confirm-email/#{&1}")
    # An earlier try may have ended differently
    socket = clear_flash(socket)

    case Accounts.request_email_change(user, user_params, url_fun) do
      {:ok, :confirmation_sent} ->
        info = "A link to confirm your email change has been sent to the new address."
        {:noreply, put_flash(socket, :info, info)}

      {:ok, :changed} ->
        {:noreply,
         socket
         |> put_flash(:info, "Email changed successfully.")
         |> push_navigate(to: ~p"/users/settings")}

      {:error, {:rate_limited, seconds}} ->
        message = "Too many email changes. Try again in #{Wait.in_words(seconds)}."
        {:noreply, put_flash(socket, :error, message)}

      {:error, {:email_rate_limited, seconds}} ->
        message =
          "Too many messages were sent to that address. Try again in #{Wait.in_words(seconds)}."

        {:noreply, put_flash(socket, :error, message)}

      {:error, :not_sent} ->
        message = "The confirmation email couldn't be sent, so nothing has changed."
        {:noreply, put_flash(socket, :error, message)}

      {:error, changeset} ->
        {:noreply, assign(socket, :email_form, to_form(changeset))}
    end
  end

  def handle_event("validate_password", params, socket) do
    %{"user" => user_params} = params

    password_form =
      socket.assigns.current_scope.user
      |> Accounts.change_user_password(user_params, hash_password: false)
      |> Map.put(:action, :validate)
      |> to_form()

    {:noreply, assign(socket, password_form: password_form)}
  end

  def handle_event("update_password", params, socket) do
    %{"user" => user_params} = params
    user = socket.assigns.current_scope.user
    true = Accounts.sudo_mode?(user)

    case Accounts.change_user_password(user, user_params) do
      %{valid?: true} = changeset ->
        {:noreply, assign(socket, trigger_submit: true, password_form: to_form(changeset))}

      changeset ->
        {:noreply, assign(socket, password_form: to_form(changeset, action: :insert))}
    end
  end
end
