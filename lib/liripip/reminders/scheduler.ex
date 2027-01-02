defmodule Liripip.Reminders.Scheduler do
  @moduledoc """
  Sends reminders on every quarter of an hour, and once at the start to catch
  up. People choose whole hours, and every timezone is a multiple of 15 minutes
  from UTC, so that is when they are due.
  """
  use GenServer

  require Logger

  alias Liripip.{Accounts, Reminders}

  @quarter :timer.minutes(15)

  def start_link(opts), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  @impl true
  def init(opts) do
    config = Application.get_env(:liripip, __MODULE__, [])

    if Accounts.mail_enabled?() and Keyword.get(config, :enabled, true),
      do: {:ok, Keyword.fetch!(opts, :links), {:continue, :send}},
      else: :ignore
  end

  @impl true
  def handle_continue(:send, links), do: {:noreply, send_due(links)}

  @impl true
  def handle_info(:send, links), do: {:noreply, send_due(links)}

  defp send_due(links) do
    try do
      Reminders.send_due(links)
    rescue
      # Without this, a database that is away for a moment would make this
      # process fail over and over, and take the rest of the app down with it
      error -> Logger.error("Could not check reminders: #{Exception.message(error)}")
    end

    Process.send_after(self(), :send, until_next(System.system_time(:millisecond)))
    links
  end

  @doc """
  The milliseconds until just after the next quarter of an hour.

  A second late, since being a moment early would mean waiting for the next.
  """
  def until_next(now), do: @quarter - rem(now, @quarter) + :timer.seconds(1)
end
