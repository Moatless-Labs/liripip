defmodule LiripipWeb.Layouts do
  @moduledoc """
  This module holds layouts and related functionality
  used by your application.
  """
  use LiripipWeb, :html

  # Embed all files in layouts/* within this module.
  # The default root.html.heex file contains the HTML
  # skeleton of your application, namely HTML headers
  # and other static content.
  embed_templates "layouts/*"

  @doc """
  Renders your app layout.

  This function is typically invoked from every template,
  and it often contains your application menu, sidebar,
  or similar.

  ## Examples

      <Layouts.app flash={@flash}>
        <h1>Content</h1>
      </Layouts.app>

  """
  attr :flash, :map, required: true, doc: "the map of flash messages"

  attr :current_scope, :map,
    default: nil,
    doc: "the current [scope](https://hexdocs.pm/phoenix/scopes.html)"

  attr :wide, :boolean, default: false, doc: "use the full width instead of a text column"

  slot :inner_block, required: true
  slot :actions, doc: "page actions, shown in the header"

  def app(assigns) do
    ~H"""
    <header class="flex flex-wrap items-center gap-x-6 gap-y-2 px-4 py-3 sm:px-8">
      <a href={~p"/"} class="mr-auto flex items-center gap-2">
        <img src={~p"/images/logo.svg"} width="36" height="36" alt="" />
        <span class="font-wordmark text-3xl leading-none">Liripip</span>
      </a>
      {render_slot(@actions)}
      <nav aria-label="Account" class="flex items-center gap-5 text-base">
        <%= if @current_scope do %>
          <.link href={~p"/users/settings"} class="hover:underline" title={@current_scope.user.email}>
            Settings
          </.link>
          <.link href={~p"/users/log-out"} method="delete" class="hover:underline">Log out</.link>
        <% else %>
          <.link navigate={~p"/users/log-in"} class="hover:underline">Log in</.link>
          <.link
            :if={Liripip.Accounts.signup_enabled?()}
            navigate={~p"/users/register"}
            class="hover:underline"
          >
            Sign up
          </.link>
        <% end %>
        <.theme_toggle />
      </nav>
    </header>

    <.confirm_email_banner
      :if={@current_scope && Liripip.Accounts.confirmation_needed?(@current_scope.user)}
      user={@current_scope.user}
    />

    <main class="px-4 pt-4 pb-24 sm:px-8">
      <div class={[!@wide && "mx-auto max-w-xl space-y-4 pt-8"]}>
        {render_slot(@inner_block)}
      </div>
    </main>

    <.flash_group flash={@flash} />
    """
  end

  # Accounts from before confirmation existed were never sent a link, so this
  # doesn't claim that there is one. Sending is a normal request because this is
  # on every page, and not all of them could handle an event.
  defp confirm_email_banner(assigns) do
    ~H"""
    <aside
      id="confirm-email"
      class="mx-4 rounded-field bg-base-100 px-4 py-2 sm:mx-8"
      aria-label="Email confirmation"
    >
      Confirm your email address, <strong class="wrap-anywhere">{@user.email}</strong>.
      No link in your inbox? <.link
        href={~p"/users/confirm-email"}
        method="post"
        class="font-bold underline"
        phx-no-format
      >Send a new one</.link> or <.link href={~p"/users/settings"} class="underline">change the address</.link>.
    </aside>
    """
  end

  @doc """
  Shows the flash group with standard titles and content.

  ## Examples

      <.flash_group flash={@flash} />
  """
  attr :flash, :map, required: true, doc: "the map of flash messages"
  attr :id, :string, default: "flash-group", doc: "the optional id of flash container"

  def flash_group(assigns) do
    ~H"""
    <div id={@id} aria-live="polite">
      <.flash kind={:info} flash={@flash} />
      <.flash kind={:error} flash={@flash} />

      <.flash
        id="client-error"
        kind={:error}
        title={gettext("We can't find the internet")}
        phx-disconnected={show(".phx-client-error #client-error") |> JS.remove_attribute("hidden")}
        phx-connected={hide("#client-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {gettext("Attempting to reconnect")}
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>

      <.flash
        id="server-error"
        kind={:error}
        title={gettext("Something went wrong!")}
        phx-disconnected={show(".phx-server-error #server-error") |> JS.remove_attribute("hidden")}
        phx-connected={hide("#server-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {gettext("Attempting to reconnect")}
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>
    </div>
    """
  end

  @doc """
  Provides dark vs light theme toggle based on themes defined in app.css.

  See <head> in root.html.heex which applies the theme before page load.
  """
  def theme_toggle(assigns) do
    ~H"""
    <div class="card relative flex flex-row items-center border-2 border-base-300 bg-base-300 rounded-full">
      <div class="absolute w-1/3 h-full rounded-full border-1 border-base-200 bg-base-100 brightness-200 left-0 [[data-theme=light]_&]:left-1/3 [[data-theme=dark]_&]:left-2/3 transition-[left]" />

      <button
        class="flex p-2 cursor-pointer w-1/3"
        phx-click={JS.dispatch("phx:set-theme")}
        data-phx-theme="system"
        aria-label="Use the system theme"
      >
        <.icon name="hero-computer-desktop-micro" class="size-4 opacity-75 hover:opacity-100" />
      </button>

      <button
        class="flex p-2 cursor-pointer w-1/3"
        phx-click={JS.dispatch("phx:set-theme")}
        data-phx-theme="light"
        aria-label="Use the light theme"
      >
        <.icon name="hero-sun-micro" class="size-4 opacity-75 hover:opacity-100" />
      </button>

      <button
        class="flex p-2 cursor-pointer w-1/3"
        phx-click={JS.dispatch("phx:set-theme")}
        data-phx-theme="dark"
        aria-label="Use the dark theme"
      >
        <.icon name="hero-moon-micro" class="size-4 opacity-75 hover:opacity-100" />
      </button>
    </div>
    """
  end
end
