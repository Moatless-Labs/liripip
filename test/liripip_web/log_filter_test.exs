defmodule LiripipWeb.LogFilterTest do
  # Not async: the log level is global
  use LiripipWeb.ConnCase, async: false

  import ExUnit.CaptureLog

  require Logger

  # Requests are logged as info, which the tests leave out by default
  setup do
    level = Logger.level()
    Logger.configure(level: :info)
    on_exit(fn -> Logger.configure(level: level) end)
  end

  defp log_of_request(conn, path), do: capture_log([level: :info], fn -> get(conn, path) end)

  test "no route with a token shows it in the log", %{conn: conn} do
    paths = for %{path: path} <- LiripipWeb.Router.__routes__(), path =~ ":token", do: path
    assert length(paths) >= 3

    for path <- paths do
      log = log_of_request(conn, String.replace(path, ":token", "s3cret-T_ken"))
      assert log =~ "GET " <> String.replace(path, ":token", "[FILTERED]")
      refute log =~ "s3cret"
    end
  end

  test "other paths are logged in full", %{conn: conn} do
    assert log_of_request(conn, ~p"/users/reset-password") =~ ~r"GET /users/reset-password$"m
    assert log_of_request(conn, ~p"/users/log-in") =~ "GET /users/log-in"
  end

  test "text that isn't valid doesn't break the filter" do
    event = %{level: :info, msg: {:string, <<"GET /", 255>>}, meta: %{}}
    assert LiripipWeb.LogFilter.filter(event, []) == event
  end
end
