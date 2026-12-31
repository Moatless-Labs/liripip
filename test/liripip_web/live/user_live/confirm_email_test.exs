defmodule LiripipWeb.UserLive.ConfirmEmailTest do
  use LiripipWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Liripip.AccountsFixtures

  alias Liripip.{Accounts, Repo}

  setup %{conn: conn} do
    user = unconfirmed_user_fixture()
    %{user: user, logged_in: log_in_user(conn, user)}
  end

  defp sent_path do
    assert_receive {:email, email}, 1_000
    [path] = Regex.run(~r"/users/confirm-email/\S+", email.text_body)
    path
  end

  # The page a browser ends up on
  defp open_link(conn, path, destination) do
    {:ok, conn} = conn |> live(path) |> follow_redirect(conn, destination)
    html_response(conn, 200)
  end

  test "signing up logs in and asks to confirm", %{conn: conn} do
    {:ok, lv, _html} = live(conn, ~p"/users/register")
    attrs = valid_user_attributes()
    form = form(lv, "#registration_form", user: attrs)
    render_submit(form)
    conn = follow_trigger_action(form, conn)
    assert redirected_to(conn) == ~p"/"

    conn = recycle(conn)
    {:ok, lv, _html} = live(conn, ~p"/")
    assert has_element?(lv, "#confirm-email", attrs.email)

    assert open_link(conn, sent_path(), ~p"/") =~ "Email address confirmed."
    {:ok, lv, _html} = live(conn, ~p"/")
    refute has_element?(lv, "#confirm-email")
  end

  describe "the link" do
    setup %{user: user} do
      :ok = Accounts.request_confirmation(user, &"/users/confirm-email/#{&1}")
      %{path: sent_path()}
    end

    test "works without logging in, and doesn't log in", %{conn: conn, user: user, path: path} do
      assert open_link(conn, path, ~p"/users/log-in") =~ "Email address confirmed."
      assert Repo.reload(user).confirmed_at
      assert conn |> get(~p"/") |> redirected_to() == ~p"/users/log-in"

      assert open_link(conn, path, ~p"/users/log-in") =~ "This link is invalid or has expired."
    end

    test "confirms nothing when it is only fetched", %{conn: conn, user: user, path: path} do
      assert conn |> get(path) |> html_response(200) =~ "Confirming your email address"
      refute Repo.reload(user).confirmed_at
    end
  end

  describe "sending again" do
    test "sends a working link until there were too many", %{logged_in: conn, user: user} do
      for _ <- 1..3 do
        result = post(conn, ~p"/users/confirm-email")
        assert redirected_to(result) == ~p"/"
        assert Phoenix.Flash.get(result.assigns.flash, :info) =~ "on its way to #{user.email}"
        sent_path()
      end

      result = post(conn, ~p"/users/confirm-email")
      assert Phoenix.Flash.get(result.assigns.flash, :error) =~ "Try again in 1 hour."
      refute_received {:email, _}
    end

    test "isn't offered or done once confirmed", %{conn: conn} do
      conn = log_in_user(conn, user_fixture())
      {:ok, lv, _html} = live(conn, ~p"/")
      refute has_element?(lv, "#confirm-email")
      result = post(conn, ~p"/users/confirm-email")
      assert Phoenix.Flash.get(result.assigns.flash, :info) =~ "doesn't need confirming"
      refute_received {:email, _}
    end

    test "needs a login", %{conn: conn} do
      assert conn |> post(~p"/users/confirm-email") |> redirected_to() == ~p"/users/log-in"
    end
  end
end
