# This file is responsible for configuring your application
# and its dependencies with the aid of the Config module.
#
# This configuration file is loaded before any dependency and
# is restricted to this project.

# General application configuration
import Config

config :liripip, :scopes,
  user: [
    default: true,
    module: Liripip.Accounts.Scope,
    assign_key: :current_scope,
    access_path: [:user, :id],
    schema_key: :user_id,
    schema_type: :id,
    schema_table: :users,
    test_data_fixture: Liripip.AccountsFixtures,
    test_setup_helper: :register_and_log_in_user
  ]

config :liripip,
  ecto_repos: [Liripip.Repo],
  generators: [timestamp_type: :utc_datetime]

# Elixir only knows UTC by itself
config :elixir, :time_zone_database, Tz.TimeZoneDatabase

# Configure the endpoint
config :liripip, LiripipWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [html: LiripipWeb.ErrorHTML, json: LiripipWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: Liripip.PubSub,
  live_view: [signing_salt: "bWW4QeVE"]

# Configure the mailer
#
# By default it uses the "Local" adapter which stores the emails
# locally. You can see the emails in your browser, at "/dev/mailbox".
#
# For production it's recommended to configure a different adapter
# at the `config/runtime.exs`.
config :liripip, Liripip.Mailer, adapter: Swoosh.Adapters.Local

# Whether anyone can create an account. See LIRIPIP_SIGNUP_ENABLED in runtime.exs.
config :liripip, :signup_enabled, true

# How many reverse proxies to believe about a visitor's address. See
# LIRIPIP_TRUSTED_PROXIES in runtime.exs.
config :liripip, :trusted_proxies, 0

# Email is optional. Production turns this off unless SMTP is configured.
config :liripip, :mail_enabled, true
config :liripip, :mail_from, "liripip@localhost"

# Configure esbuild (the version is required)
config :esbuild,
  version: "0.25.4",
  liripip: [
    args:
      ~w(js/app.js --bundle --target=es2022 --outdir=../priv/static/assets/js --external:/fonts/* --external:/images/* --alias:@=.),
    cd: Path.expand("../assets", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure tailwind (the version is required)
config :tailwind,
  version: "4.1.12",
  liripip: [
    args: ~w(
      --input=assets/css/app.css
      --output=priv/static/assets/css/app.css
    ),
    cd: Path.expand("..", __DIR__)
  ]

# Configure Elixir's Logger
config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

# Use Jason for JSON parsing in Phoenix
config :phoenix, :json_library, Jason

# Import environment specific config. This must remain at the bottom
# of this file so it overrides the configuration defined above.
import_config "#{config_env()}.exs"
