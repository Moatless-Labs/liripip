defmodule LiripipWeb.Wait do
  @moduledoc """
  Words for how long to wait after too many attempts.
  """

  @doc """
  Rounds up, so that nobody is told to come back too early.

      iex> LiripipWeb.Wait.in_words(1)
      "1 minute"
      iex> LiripipWeb.Wait.in_words(241)
      "5 minutes"
      iex> LiripipWeb.Wait.in_words(3600)
      "1 hour"
  """
  def in_words(seconds) do
    case ceil(seconds / 60) do
      1 -> "1 minute"
      60 -> "1 hour"
      minutes -> "#{minutes} minutes"
    end
  end
end
