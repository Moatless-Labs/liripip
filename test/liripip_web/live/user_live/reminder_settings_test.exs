defmodule LiripipWeb.UserLive.ReminderSettingsTest do
  # Not async: whether there is email is a global setting
  use LiripipWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Liripip.AccountsFixtures

  alias Liripip.Accounts.Scope
  alias Liripip.Reminders

  defp open_settings(conn, user) do
    {:ok, lv, _html} = conn |> log_in_user(user) |> live(~p"/users/settings")
    lv
  end

  defp save(lv, params),
    do: lv |> form("#reminder_form", reminder: params) |> render_submit()

  test "are off at first, and can be turned on and off", %{conn: conn} do
    user = user_fixture()
    scope = Scope.for_user(user)
    lv = open_settings(conn, user)
    refute has_element?(lv, "#reminder_form input[type=checkbox][checked]")
    assert has_element?(lv, "#reminder_form option[value='8'][selected]", "08:00")

    assert save(lv, %{enabled: true, hour: 21}) =~ "21:00"
    assert %{enabled: true, hour: 21} = Reminders.get_reminder(scope)

    lv = open_settings(conn, user)
    assert has_element?(lv, "#reminder_form input[type=checkbox][checked]")
    assert has_element?(lv, "#reminder_form option[value='21'][selected]")

    assert save(lv, %{enabled: false}) =~ "Reminders are off"
    assert %{enabled: false, hour: 21, next_at: nil} = Reminders.get_reminder(scope)
  end

  test "need a confirmed address", %{conn: conn} do
    lv = open_settings(conn, unconfirmed_user_fixture())
    assert has_element?(lv, "#reminders-unconfirmed")
    refute has_element?(lv, "#reminder_form")
  end

  test "are not offered without email", %{conn: conn} do
    Application.put_env(:liripip, :mail_enabled, false)
    on_exit(fn -> Application.put_env(:liripip, :mail_enabled, true) end)
    lv = open_settings(conn, user_fixture())
    refute has_element?(lv, "#reminder_form")
    refute has_element?(lv, "#reminders-unconfirmed")
  end
end
