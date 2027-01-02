defmodule LiripipWeb.ReminderLinks do
  @moduledoc """
  The links in reminder emails.

  The one for turning reminders off works without logging in. It is signed
  rather than stored, and doesn't expire: people may use it in an old email,
  and all it can do is turn reminders off.
  """
  use LiripipWeb, :verified_routes

  @salt "turn off reminders"

  def app, do: url(~p"/")

  def turn_off(user_id) do
    token = Phoenix.Token.sign(LiripipWeb.Endpoint, @salt, user_id)
    url(~p"/reminders/turn-off/#{token}")
  end

  @doc """
  Returns `{:ok, user_id}` if the token is from one of our links.
  """
  def verify_turn_off(token),
    do: Phoenix.Token.verify(LiripipWeb.Endpoint, @salt, token, max_age: :infinity)
end
