defmodule LiripipWeb.LogFilter do
  @moduledoc """
  Hides the secret part of emailed links in the log.

  Phoenix logs the path of every request, and whoever reads the log could
  otherwise use such a link before it expires. Phoenix's `:filter_parameters`
  covers parameters, but not the path.
  """

  # The routes in the router that end in a `:token`
  @secret_link ~r"(/(?:users/(?:reset-password|confirm-email|settings/confirm-email)|reminders/turn-off)/)[^/?\s\"]+"

  @doc """
  Starts filtering everything that is logged.
  """
  def install do
    # Already there if only this application was restarted
    _ = :logger.add_primary_filter(__MODULE__, {&__MODULE__.filter/2, []})
    :ok
  end

  @doc false
  # Must not raise: Erlang's logger removes a filter that does
  def filter(%{msg: {:string, message}} = event, _) do
    case :unicode.characters_to_binary(message) do
      text when is_binary(text) -> %{event | msg: {:string, hide_secrets(text)}}
      _invalid -> event
    end
  end

  def filter(event, _), do: event

  defp hide_secrets(text), do: Regex.replace(@secret_link, text, "\\1[FILTERED]")
end
