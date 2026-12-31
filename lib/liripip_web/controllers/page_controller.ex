defmodule LiripipWeb.PageController do
  use LiripipWeb, :controller

  def home(conn, _params) do
    render(conn, :home)
  end
end
