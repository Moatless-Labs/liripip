defmodule LiripipWeb.HabitLiveTest do
  use LiripipWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Liripip.AccountsFixtures
  import Liripip.HabitsFixtures

  setup :register_and_log_in_user

  defp names(lv) do
    lv
    |> render()
    |> LazyHTML.from_document()
    |> LazyHTML.query(".tile-name")
    |> Enum.map(&LazyHTML.text/1)
  end

  test "asks visitors to log in, without calling it an error" do
    conn = get(build_conn(), ~p"/")
    assert redirected_to(conn) == ~p"/users/log-in"
    refute Phoenix.Flash.get(conn.assigns.flash, :error)
  end

  describe "the grid" do
    test "explains itself when empty", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/")
      assert has_element?(lv, "#no-habits")
    end

    test "shows the most urgent first, with the time in words", %{conn: conn, scope: scope} do
      habit_fixture(scope, name: "Fresh")
      habit_fixture(scope, name: "Late", days_ago: 11)
      habit_fixture(scope, name: "Due", days_ago: 10)
      habit_fixture(user_scope_fixture(), name: "Not mine")

      {:ok, lv, _html} = live(conn, ~p"/")
      assert names(lv) == ~w(Late Due Fresh)
      assert has_element?(lv, ".tile", "1 day overdue")
      assert has_element?(lv, ".tile", "Due today")
      assert has_element?(lv, ".tile", "10 days left")
    end

    test "picks up changes made elsewhere", %{conn: conn, scope: scope} do
      {:ok, lv, _html} = live(conn, ~p"/")
      habit_fixture(scope, name: "From another tab")
      assert names(lv) == ["From another tab"]
    end

    test "moves on when the day changes", %{conn: conn, scope: scope} do
      habit_fixture(scope)
      {:ok, lv, _html} = live(conn, ~p"/")

      # Pretend the page was loaded yesterday
      :sys.replace_state(lv.pid, fn state ->
        update_in(state.socket, fn socket ->
          Phoenix.Component.assign(socket, today: Date.add(socket.assigns.today, -1), habits: [])
        end)
      end)

      send(lv.pid, :check_day)
      assert names(lv) == ["Water the plants"]
    end
  end
end
