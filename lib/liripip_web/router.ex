defmodule LiripipWeb.Router do
  use LiripipWeb, :router

  import LiripipWeb.APIAuth
  import LiripipWeb.UserAuth

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {LiripipWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
    plug :fetch_current_scope_for_user
  end

  pipeline :api do
    plug :accepts, ["json"]
    plug :refuse_null_characters
  end

  # See docs/api.md. From the first release on, apps in use depend on this
  # version, so it can only get additions then. Other changes need a new one.
  scope "/api/v1", LiripipWeb.API do
    pipe_through :api

    get "/", ServerController, :show
    post "/tokens", TokenController, :create

    scope "/" do
      pipe_through :require_device

      delete "/tokens/current", TokenController, :delete

      resources "/habits", HabitController, except: [:new, :edit]
      post "/habits/:id/archive", HabitController, :archive
      post "/habits/:id/restore", HabitController, :restore
      post "/habits/:id/completions", CompletionController, :create
      delete "/habits/:id/completions/:date", CompletionController, :delete
      put "/sort", HabitController, :sort
      get "/groups", GroupController, :index
    end

    match :*, "/*path", ServerController, :not_found
  end

  # Enable LiveDashboard and Swoosh mailbox preview in development
  if Application.compile_env(:liripip, :dev_routes) do
    # If you want to use the LiveDashboard in production, you should put
    # it behind authentication and allow only admins to access it.
    # If your application does not have an admins-only section yet,
    # you can use Plug.BasicAuth to set up some basic authentication
    # as long as you are also using SSL (which you should anyway).
    import Phoenix.LiveDashboard.Router

    scope "/dev" do
      pipe_through :browser

      live_dashboard "/dashboard", metrics: LiripipWeb.Telemetry
      forward "/mailbox", Plug.Swoosh.MailboxPreview
    end
  end

  ## Authentication routes

  scope "/", LiripipWeb do
    pipe_through [:browser, :require_authenticated_user]

    live_session :require_authenticated_user,
      on_mount: [{LiripipWeb.UserAuth, :require_authenticated}] do
      live "/", HabitLive.Index, :index
      live "/habits/new", HabitLive.Index, :new
      live "/habits/archived", HabitLive.Archived, :index
      live "/habits/done", HabitLive.Done, :index
      live "/habits/:id/edit", HabitLive.Index, :edit
      live "/habits/:id/statistics", HabitLive.Statistics, :show
      live "/groups", HabitLive.Groups, :index
      live "/statistics", HabitLive.Overview, :index

      live "/users/settings", UserLive.Settings, :edit
      live "/users/settings/confirm-email/:token", UserLive.Settings, :confirm_email
    end

    post "/users/update-password", UserSessionController, :update_password
    post "/users/confirm-email", UserConfirmationController, :create
  end

  scope "/", LiripipWeb do
    pipe_through [:browser]

    live_session :current_user,
      on_mount: [{LiripipWeb.UserAuth, :mount_current_scope}] do
      live "/users/register", UserLive.Registration, :new
      live "/users/log-in", UserLive.Login, :new
      live "/users/reset-password", UserLive.ForgotPassword, :new
      live "/users/reset-password/:token", UserLive.ResetPassword, :edit
      # Here because the email may be opened where nobody is logged in
      live "/users/confirm-email/:token", UserLive.ConfirmEmail, :edit
      live "/reminders/turn-off/:token", UserLive.TurnOffReminders, :edit
    end

    post "/users/log-in", UserSessionController, :create
    delete "/users/log-out", UserSessionController, :delete
  end

  # Outside the :browser pipeline, because mail programs send this themselves:
  # they have no session, and no CSRF token. The signed token is what counts.
  scope "/", LiripipWeb do
    post "/reminders/turn-off/:token", ReminderController, :turn_off
  end
end
