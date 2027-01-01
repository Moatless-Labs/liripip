defmodule Liripip.BrokenMailAdapter do
  @moduledoc """
  A mail server that is down, or fails with the `:error` in its settings.
  """
  use Swoosh.Adapter

  @impl true
  def deliver(_email, config), do: {:error, config[:error] || :connection_refused}
end
