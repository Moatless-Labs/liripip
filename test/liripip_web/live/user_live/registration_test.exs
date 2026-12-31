defmodule LiripipWeb.UserLive.RegistrationTest do
  use LiripipWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Liripip.AccountsFixtures

  describe "Registration page" do
    test "renders registration page", %{conn: conn} do
      {:ok, _lv, html} = live(conn, ~p"/users/register")

      assert html =~ "Register"
      assert html =~ "Log in"
    end

    test "redirects if already logged in", %{conn: conn} do
      result =
        conn
        |> log_in_user(user_fixture())
        |> live(~p"/users/register")
        |> follow_redirect(conn, ~p"/")

      assert {:ok, _conn} = result
    end

    test "renders errors for invalid data", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/users/register")

      result =
        lv
        |> element("#registration_form")
        |> render_change(user: %{"email" => "with spaces", "password" => "short"})

      assert result =~ "Register"
      assert result =~ "must have the @ sign and no spaces"
      assert result =~ "should be at least 12 character"
    end
  end

  describe "register user" do
    test "creates the account and logs in", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/users/register")

      email = unique_user_email()
      form = form(lv, "#registration_form", user: valid_user_attributes(email: email))
      render_submit(form)
      conn = follow_trigger_action(form, conn)

      assert redirected_to(conn) == ~p"/"
      assert get_session(conn, :user_token)
      assert Phoenix.Flash.get(conn.assigns.flash, :info) =~ "Welcome to Liripip!"
      assert html_response(get(conn, ~p"/"), 200) =~ email
    end

    test "takes the timezone from the browser", %{conn: conn} do
      conn = put_connect_params(conn, %{"timezone" => "America/Chicago"})
      {:ok, lv, _html} = live(conn, ~p"/users/register")
      email = unique_user_email()

      lv
      |> form("#registration_form", user: valid_user_attributes(email: email))
      |> render_submit()

      assert Liripip.Accounts.get_user_by_email(email).timezone == "America/Chicago"
    end

    test "renders errors for duplicated email", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/users/register")

      user = user_fixture(%{email: "test@email.com"})

      result =
        lv
        |> form("#registration_form",
          user: valid_user_attributes(email: user.email)
        )
        |> render_submit()

      assert result =~ "has already been taken"
    end
  end

  describe "too many signups" do
    test "are refused with the time to wait, for that visitor only", %{conn: conn} do
      visitor = LiripipWeb.Visitor.id(conn)

      for _ <- 1..10,
          do:
            {:ok, _} = Liripip.Accounts.register_user(valid_user_attributes(), nil, visitor, & &1)

      attrs = valid_user_attributes()
      assert sign_up(conn, attrs) =~ "Try again in 1 hour."
      refute Liripip.Accounts.get_user_by_email(attrs.email)

      sign_up(build_visitor(), attrs)
      assert Liripip.Accounts.get_user_by_email(attrs.email)
    end

    defp sign_up(conn, attrs) do
      {:ok, lv, _html} = live(conn, ~p"/users/register")
      lv |> form("#registration_form", user: attrs) |> render_submit()
    end
  end

  describe "registration navigation" do
    test "redirects to login page when the Log in button is clicked", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/users/register")

      {:ok, _login_live, login_html} =
        lv
        |> element("main a", "Log in")
        |> render_click()
        |> follow_redirect(conn, ~p"/users/log-in")

      assert login_html =~ "Log in"
    end
  end
end
