defmodule LiripipWeb.API.ServerController do
  use LiripipWeb, :controller

  action_fallback LiripipWeb.API.FallbackController

  @version Mix.Project.config()[:version]

  @doc """
  Lets an app check that an address leads to Liripip, before asking for a password.
  """
  def show(conn, _params), do: json(conn, %{data: %{name: "Liripip", version: @version}})

  @doc """
  Without this, unknown addresses would get a page of HTML.
  """
  def not_found(_conn, _params), do: {:error, :not_found}
end
