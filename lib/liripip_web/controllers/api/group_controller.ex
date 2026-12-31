defmodule LiripipWeb.API.GroupController do
  use LiripipWeb, :controller

  alias Liripip.Habits

  def index(conn, _params) do
    groups = Habits.list_groups(conn.assigns.current_scope)
    json(conn, %{data: for(group <- groups, do: %{id: group.id, name: group.name})})
  end
end
