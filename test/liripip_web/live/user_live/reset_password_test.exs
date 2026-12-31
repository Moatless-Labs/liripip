defmodule LiripipWeb.UserLive.ResetPasswordTest do
  # Not async: mail settings are global, and the reset email is sent from
  # another process, which needs the shared sandbox.
  use LiripipWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Swoosh.TestAssertions
  import Liripip.AccountsFixtures

  alias Liripip.Accounts
  alias Liripip.Accounts.UserToken
  alias Liripip.Repo

  setup :set_swoosh_global

  setup do
    %{user: user_fixture()}
  end

  defp disable_mail(_context) do
    Application.put_env(:liripip, :mail_enabled, false)
    on_exit(fn -> Application.put_env(:liripip, :mail_enabled, true) end)
  end

  defp reset_token(user) do
    extract_user_token(&Accounts.deliver_user_reset_password_instructions(user, &1))
  end

  describe "asking for a link" do
    test "emails a working link", %{conn: conn, user: user} do
      {:ok, lv, _html} = live(conn, ~p"/users/reset-password")

      {:ok, _lv, html} =
        lv
        |> form("#forgot_password_form", user: %{email: user.email})
        |> render_submit()
        |> follow_redirect(conn, ~p"/users/log-in")

      assert html =~ "If that email has an account"
      assert_receive {:email, email}, 1_000
      assert email.to == [{"", user.email}]
      [path] = Regex.run(~r"/users/reset-password/\S+", email.text_body)
      assert {:ok, _lv, _html} = live(conn, path)
    end

    test "does not disclose unknown addresses", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/users/reset-password")

      {:ok, _lv, html} =
        lv
        |> form("#forgot_password_form", user: %{email: "nobody@example.com"})
        |> render_submit()
        |> follow_redirect(conn, ~p"/users/log-in")

      assert html =~ "If that email has an account"
      refute_email_sent()
    end
  end

  describe "asking for too many links" do
    defp ask(conn, email) do
      {:ok, lv, _html} = live(conn, ~p"/users/reset-password")

      {:ok, _lv, html} =
        lv
        |> form("#forgot_password_form", user: %{email: email})
        |> render_submit()
        |> follow_redirect(conn, ~p"/users/log-in")

      assert html =~ "If that email has an account"
    end

    test "sends 3 to one address, whoever asks", %{user: user} do
      for _ <- 1..3 do
        ask(build_visitor(), user.email)
        assert_receive {:email, _}, 1_000
      end

      ask(build_visitor(), String.upcase(user.email))
      refute_receive {:email, _}, 100
    end

    test "sends none after 20 requests by one visitor", %{conn: conn, user: user} do
      for _ <- 1..20, do: ask(conn, unique_user_email())
      ask(conn, user.email)
      refute_receive {:email, _}, 100

      ask(build_visitor(), user.email)
      assert_receive {:email, _}, 1_000
    end
  end

  describe "using a link" do
    test "changes the password once and ends other sessions", %{conn: conn, user: user} do
      session = Accounts.generate_user_session_token(user)
      token = reset_token(user)
      {:ok, lv, _html} = live(conn, ~p"/users/reset-password/#{token}")

      params = %{password: "a brand new one", password_confirmation: "a brand new one"}

      {:ok, _lv, html} =
        lv
        |> form("#reset_password_form", user: params)
        |> render_submit()
        |> follow_redirect(conn, ~p"/users/log-in")

      assert html =~ "Password saved"
      assert Accounts.get_user_by_email_and_password(user.email, "a brand new one")
      refute Accounts.get_user_by_session_token(session)

      assert {:error, {:live_redirect, %{to: "/users/reset-password"}}} =
               live(conn, ~p"/users/reset-password/#{token}")
    end

    test "shows validation errors", %{conn: conn, user: user} do
      {:ok, lv, _html} = live(conn, ~p"/users/reset-password/#{reset_token(user)}")

      html =
        lv
        |> form("#reset_password_form", user: %{password: "short", password_confirmation: "no"})
        |> render_submit()

      assert html =~ "should be at least 12 character"
      assert html =~ "does not match password"
    end

    test "rejects malformed and expired links", %{conn: conn, user: user} do
      assert {:error, {:live_redirect, _}} = live(conn, ~p"/users/reset-password/oops")

      token = reset_token(user)
      old = DateTime.add(DateTime.utc_now(:second), -61, :minute)
      Repo.update_all(UserToken, set: [inserted_at: old])
      assert {:error, {:live_redirect, _}} = live(conn, ~p"/users/reset-password/#{token}")
    end
  end

  describe "when the mail server is down" do
    setup do
      config = Application.fetch_env!(:liripip, Liripip.Mailer)
      Application.put_env(:liripip, Liripip.Mailer, adapter: Liripip.BrokenMailAdapter)
      on_exit(fn -> Application.put_env(:liripip, Liripip.Mailer, config) end)
      %{mailer_config: config}
    end

    @tag :capture_log
    test "an email change says so and can be tried again", context do
      %{conn: conn, user: user, mailer_config: config} = context
      {:ok, lv, _html} = live(log_in_user(conn, user), ~p"/users/settings")
      form = form(lv, "#email_form", user: %{email: unique_user_email()})

      for _ <- 1..4, do: assert(render_submit(form) =~ "couldn&#39;t be sent")

      Application.put_env(:liripip, Liripip.Mailer, config)
      assert render_submit(form) =~ "A link to confirm your email"
    end
  end

  describe "without email" do
    setup :disable_mail

    test "points people to the administrator", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/users/reset-password")
      assert has_element?(lv, "#reset-by-admin")
      refute has_element?(lv, "#forgot_password_form")
    end

    test "nobody is asked to confirm their address", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/users/register")
      attrs = valid_user_attributes()
      form = form(lv, "#registration_form", user: attrs)
      render_submit(form)
      conn = follow_trigger_action(form, conn)

      {:ok, lv, _html} = live(recycle(conn), ~p"/")
      refute has_element?(lv, "#confirm-email")
      refute_receive {:email, _}, 100
      assert %{confirmed_at: nil} = Accounts.get_user_by_email(attrs.email)
    end

    test "changes the account email straight away", %{conn: conn, user: user} do
      conn = log_in_user(conn, user)
      {:ok, lv, _html} = live(conn, ~p"/users/settings")
      email = unique_user_email()

      {:ok, _lv, html} =
        lv
        |> form("#email_form", user: %{email: email})
        |> render_submit()
        |> follow_redirect(conn, ~p"/users/settings")

      assert html =~ "Email changed successfully."
      # Nobody has checked the new address
      assert %{confirmed_at: nil} = Accounts.get_user_by_email(email)
    end
  end
end
