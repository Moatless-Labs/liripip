defmodule LiripipWeb.UserLive.TurnOffRemindersTest do
  use LiripipWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Liripip.AccountsFixtures

  alias Liripip.Reminders
  alias LiripipWeb.ReminderLinks

  setup do
    scope = user_scope_fixture()
    {:ok, _} = Reminders.save_reminder(scope, %{enabled: true})
    %{scope: scope, path: URI.parse(ReminderLinks.turn_off(scope.user.id)).path}
  end

  defp on?(scope), do: Reminders.get_reminder(scope).enabled

  # Changes the user id, but keeps the signature
  defp alter(path) do
    [head, _data, signature] = String.split(path, ".")
    data = Base.url_encode64(:erlang.term_to_binary({1, 1, 86_400}), padding: false)
    Enum.join([head, data, signature], ".")
  end

  test "asks before turning reminders off, without logging in", context do
    %{conn: conn, scope: scope, path: path} = context
    {:ok, lv, _html} = live(conn, path)
    assert on?(scope)

    lv |> element("#turn-off-reminders") |> render_click()
    assert has_element?(lv, "#reminders-off")
    refute on?(scope)
  end

  test "an altered link shows an error and changes nothing", context do
    %{conn: conn, scope: scope, path: path} = context

    for path <- [alter(path), path <> "x", ~p"/reminders/turn-off/oops"] do
      {:ok, lv, _html} = live(conn, path)
      assert has_element?(lv, "#invalid-link")
      refute has_element?(lv, "#turn-off-reminders")
      assert post(conn, path).status == 400
    end

    assert on?(scope)
  end

  test "the unsubscribe button of mail programs turns them off at once", context do
    %{conn: conn, scope: scope, path: path} = context
    conn = post(conn, path, %{"List-Unsubscribe" => "One-Click"})
    assert conn.status == 200
    refute on?(scope)
  end
end
