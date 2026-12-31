defmodule LiripipWeb.UserLive.SignupDisabledTest do
  # Not async: the setting is global.
  use LiripipWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Liripip.AccountsFixtures

  alias Liripip.Accounts

  defp disable_signup do
    Application.put_env(:liripip, :signup_enabled, false)
    on_exit(fn -> Application.put_env(:liripip, :signup_enabled, true) end)
  end

  test "the registration page turns people away", %{conn: conn} do
    disable_signup()

    assert {:error, {:live_redirect, %{to: "/users/log-in", flash: %{"error" => message}}}} =
             live(conn, ~p"/users/register")

    assert message =~ "Signup is closed"
  end

  test "a form that was already open cannot create an account", %{conn: conn} do
    {:ok, lv, _html} = live(conn, ~p"/users/register")
    disable_signup()
    attrs = valid_user_attributes()

    lv |> form("#registration_form", user: attrs) |> render_submit()

    assert_redirect(lv, ~p"/users/log-in")
    refute Accounts.get_user_by_email(attrs.email)
  end

  test "signup links are hidden", %{conn: conn} do
    disable_signup()
    {:ok, _lv, html} = live(conn, ~p"/users/log-in")
    refute html =~ "Sign up"
    refute html =~ ~p"/users/register"
  end

  test "administrators can still create accounts" do
    disable_signup()

    assert {:error, :signup_disabled} =
             Accounts.register_user(valid_user_attributes(), nil, :visitor, & &1)

    assert {:ok, _user} = Accounts.create_user(valid_user_attributes())
  end
end
