defmodule Liripip.BrokenMailAdapter do
  @moduledoc """
  A mail server that is down, or fails with the `:error` in its settings.

  With `:hang` it never answers, and with `:crash` sending raises.
  """
  use Swoosh.Adapter

  @impl true
  def deliver(_email, config) do
    if config[:hang], do: Process.sleep(:infinity)
    if config[:crash], do: raise("crashed")
    {:error, config[:error] || :connection_refused}
  end
end
