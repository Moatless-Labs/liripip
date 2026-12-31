defmodule Liripip.BrokenMailAdapter do
  @moduledoc """
  A mail server that is down.
  """
  use Swoosh.Adapter

  @impl true
  def deliver(_email, _config), do: {:error, :connection_refused}
end
