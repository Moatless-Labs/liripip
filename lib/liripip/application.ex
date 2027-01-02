defmodule Liripip.Application do
  # See https://hexdocs.pm/elixir/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    LiripipWeb.LogFilter.install()

    children = [
      LiripipWeb.Telemetry,
      Liripip.Repo,
      {DNSCluster, query: Application.get_env(:liripip, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: Liripip.PubSub},
      {Task.Supervisor, name: Liripip.TaskSupervisor},
      {Liripip.RateLimit, []},
      # Start to serve requests
      LiripipWeb.Endpoint,
      # After the endpoint, which knows the address for the links
      {Liripip.Reminders.Scheduler, links: LiripipWeb.ReminderLinks}
    ]

    # See https://hexdocs.pm/elixir/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: Liripip.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    LiripipWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
