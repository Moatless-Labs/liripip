defmodule LiripipWeb.PageControllerTest do
  use LiripipWeb.ConnCase

  test "GET /", %{conn: conn} do
    conn = get(conn, ~p"/")
    assert html_response(conn, 200) =~ "Liripip"
  end
end
