import Config

# config/runtime.exs is executed for all environments, including
# during releases. It is executed after compilation and before the
# system starts, so it is typically used to load production configuration
# and secrets from environment variables or elsewhere. Do not define
# any compile-time configuration in here, as it won't be applied.
# The block below contains prod specific runtime configuration.

# ## Using releases
#
# If you use `mix release`, you need to explicitly enable the server
# by passing the PHX_SERVER=true when you start it:
#
#     PHX_SERVER=true bin/liripip start
#
# Alternatively, you can use `mix phx.gen.release` to generate a `bin/server`
# script that automatically sets the env var above.
if System.get_env("PHX_SERVER") do
  config :liripip, LiripipWeb.Endpoint, server: true
end

config :liripip, LiripipWeb.Endpoint,
  http: [port: String.to_integer(System.get_env("PORT", "4000"))]

if config_env() == :prod do
  database_url =
    System.get_env("DATABASE_URL") ||
      raise """
      environment variable DATABASE_URL is missing.
      For example: ecto://USER:PASS@HOST/DATABASE
      """

  maybe_ipv6 = if System.get_env("ECTO_IPV6") in ~w(true 1), do: [:inet6], else: []

  config :liripip, Liripip.Repo,
    # ssl: true,
    url: database_url,
    pool_size: String.to_integer(System.get_env("POOL_SIZE") || "10"),
    # For machines with several cores, consider starting multiple pools of `pool_size`
    # pool_count: 4,
    socket_options: maybe_ipv6

  # The secret key base is used to sign/encrypt cookies and other secrets.
  # A default value is used in config/dev.exs and config/test.exs but you
  # want to use a different value for prod and you most likely don't want
  # to check this value into version control, so we use an environment
  # variable instead.
  secret_key_base =
    System.get_env("SECRET_KEY_BASE") ||
      raise """
      environment variable SECRET_KEY_BASE is missing.
      You can generate one by calling: mix phx.gen.secret
      """

  host = System.get_env("PHX_HOST") || "example.com"

  config :liripip, :dns_cluster_query, System.get_env("DNS_CLUSTER_QUERY")

  config :liripip, LiripipWeb.Endpoint,
    url: [host: host, port: 443, scheme: "https"],
    http: [
      # Enable IPv6 and bind on all interfaces.
      # Set it to  {0, 0, 0, 0, 0, 0, 0, 1} for local network only access.
      # See the documentation on https://hexdocs.pm/bandit/Bandit.html#t:options/0
      # for details about using IPv6 vs IPv4 and loopback vs public addresses.
      ip: {0, 0, 0, 0, 0, 0, 0, 0}
    ],
    secret_key_base: secret_key_base

  # ## SSL Support
  #
  # To get SSL working, you will need to add the `https` key
  # to your endpoint configuration:
  #
  #     config :liripip, LiripipWeb.Endpoint,
  #       https: [
  #         ...,
  #         port: 443,
  #         cipher_suite: :strong,
  #         keyfile: System.get_env("SOME_APP_SSL_KEY_PATH"),
  #         certfile: System.get_env("SOME_APP_SSL_CERT_PATH")
  #       ]
  #
  # The `cipher_suite` is set to `:strong` to support only the
  # latest and more secure SSL ciphers. This means old browsers
  # and clients may not be supported. You can set it to
  # `:compatible` for wider support.
  #
  # `:keyfile` and `:certfile` expect an absolute path to the key
  # and cert in disk or a relative path inside priv, for example
  # "priv/ssl/server.key". For all supported SSL configuration
  # options, see https://hexdocs.pm/plug/Plug.SSL.html#configure/1
  #
  # We also recommend setting `force_ssl` in your config/prod.exs,
  # ensuring no data is ever sent via http, always redirecting to https:
  #
  #     config :liripip, LiripipWeb.Endpoint,
  #       force_ssl: [hsts: true]
  #
  # Check `Plug.SSL` for all available options in `force_ssl`.

  case System.get_env("LIRIPIP_SIGNUP_ENABLED", "true") do
    "true" ->
      config :liripip, :signup_enabled, true

    "false" ->
      config :liripip, :signup_enabled, false

    # A typo must not silently leave signup open
    other ->
      raise "LIRIPIP_SIGNUP_ENABLED must be true or false, got: #{inspect(other)}"
  end

  trusted_proxies = System.get_env("LIRIPIP_TRUSTED_PROXIES", "0")

  case Integer.parse(trusted_proxies) do
    {count, ""} when count >= 0 ->
      config :liripip, :trusted_proxies, count

    _ ->
      raise "LIRIPIP_TRUSTED_PROXIES must be a number, got: #{inspect(trusted_proxies)}"
  end

  # Email is optional. Without SMTP_HOST, password reset by email is
  # unavailable and an administrator resets passwords instead.
  smtp_host = System.get_env("SMTP_HOST")
  config :liripip, :mail_enabled, smtp_host not in [nil, ""]

  if smtp_host not in [nil, ""] do
    # Empty instead of missing, which Swoosh refuses even without a login
    smtp_username = System.get_env("SMTP_USERNAME", "")

    mail_from =
      System.get_env("MAIL_FROM") ||
        raise "environment variable MAIL_FROM is required when SMTP_HOST is set"

    config :liripip, :mail_from, mail_from

    tls_options = [
      verify: :verify_peer,
      cacerts: :public_key.cacerts_get(),
      server_name_indication: String.to_charlist(smtp_host),
      customize_hostname_check: [
        match_fun: :public_key.pkix_verify_hostname_match_fun(:https)
      ],
      depth: 4
    ]

    config :liripip, Liripip.Mailer,
      adapter: Swoosh.Adapters.SMTP,
      relay: smtp_host,
      port: String.to_integer(System.get_env("SMTP_PORT") || "587"),
      username: smtp_username,
      password: System.get_env("SMTP_PASSWORD", ""),
      auth: if(smtp_username == "", do: :never, else: :always),
      # SMTP_SSL=true is for servers that expect TLS from the first byte,
      # usually on port 465. Otherwise STARTTLS is required unless disabled.
      ssl: System.get_env("SMTP_SSL") == "true",
      tls:
        if(System.get_env("SMTP_SSL") == "true" or System.get_env("SMTP_STARTTLS") == "false",
          do: :never,
          else: :always
        ),
      tls_options: tls_options,
      sockopts: if(System.get_env("SMTP_SSL") == "true", do: tls_options, else: []),
      retries: 1
  end
end
