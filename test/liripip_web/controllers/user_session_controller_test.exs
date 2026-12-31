defmodule LiripipWeb.UserSessionControllerTest do
  use LiripipWeb.ConnCase, async: true

  import Liripip.AccountsFixtures

  setup do
    %{user: user_fixture()}
  end

  describe "POST /users/log-in - email and password" do
    test "logs the user in", %{conn: conn, user: user} do
      conn =
        post(conn, ~p"/users/log-in", %{
          "user" => %{"email" => user.email, "password" => valid_user_password()}
        })

      assert get_session(conn, :user_token)
      assert redirected_to(conn) == ~p"/"

      # Now do a logged in request and assert on the menu
      conn = get(conn, ~p"/")
      response = html_response(conn, 200)
      assert response =~ user.email
      assert response =~ ~p"/users/settings"
      assert response =~ ~p"/users/log-out"
    end

    test "logs the user in with remember me", %{conn: conn, user: user} do
      conn =
        post(conn, ~p"/users/log-in", %{
          "user" => %{
            "email" => user.email,
            "password" => valid_user_password(),
            "remember_me" => "true"
          }
        })

      assert conn.resp_cookies["_liripip_web_user_remember_me"]
      assert redirected_to(conn) == ~p"/"
    end

    test "logs the user in with return to", %{conn: conn, user: user} do
      conn =
        conn
        |> init_test_session(user_return_to: "/foo/bar")
        |> post(~p"/users/log-in", %{
          "user" => %{
            "email" => user.email,
            "password" => valid_user_password()
          }
        })

      assert redirected_to(conn) == "/foo/bar"
      assert Phoenix.Flash.get(conn.assigns.flash, :info) =~ "Welcome back!"
    end

    test "redirects to login page with invalid credentials", %{conn: conn, user: user} do
      conn =
        post(conn, ~p"/users/log-in?mode=password", %{
          "user" => %{"email" => user.email, "password" => "invalid_password"}
        })

      assert Phoenix.Flash.get(conn.assigns.flash, :error) == "Invalid email or password"
      assert redirected_to(conn) == ~p"/users/log-in"
    end
  end

  describe "too many failed logins" do
    setup %{conn: conn, user: user} do
      for _ <- 1..10, do: log_in(conn, user, "wrong")
      :ok
    end

    defp log_in(conn, user, password) do
      post(conn, ~p"/users/log-in", %{"user" => %{"email" => user.email, "password" => password}})
    end

    test "are refused with the time to wait", %{conn: conn, user: user} do
      conn = log_in(conn, user, valid_user_password())
      assert html_response(conn, 429) =~ "Try again in 5 minutes."
      assert [seconds] = get_resp_header(conn, "retry-after")
      assert String.to_integer(seconds) in 295..300
      refute get_session(conn, :user_token)
    end

    test "don't get in the way of changing the password when logged in", context do
      %{conn: conn, user: user} = context
      password = "a brand new one"

      conn =
        conn
        |> log_in_user(user)
        |> post(~p"/users/update-password", %{"user" => %{"password" => password}})

      assert redirected_to(conn) == ~p"/users/settings"
      assert get_session(conn, :user_token)
    end
  end

  describe "POST /users/update-password" do
    test "returns to settings, also a while after logging in", %{conn: conn, user: user} do
      logged_in_at = DateTime.add(DateTime.utc_now(:second), -15, :minute)

      conn =
        conn
        |> log_in_user(user, token_authenticated_at: logged_in_at)
        |> post(~p"/users/update-password", %{"user" => %{"password" => "a brand new one"}})

      assert redirected_to(conn) == ~p"/users/settings"
      assert conn |> get(~p"/users/settings") |> html_response(200) =~ "Password updated"
    end
  end

  describe "logging in while the password changes" do
    test "refuses the old password", %{conn: conn, user: user} do
      change_password_during_login(user)
      params = %{"email" => user.email, "password" => valid_user_password()}
      conn = post(conn, ~p"/users/log-in", %{"user" => params})

      assert_received :password_changed
      assert redirected_to(conn) == ~p"/users/log-in"
      assert conn.assigns.flash == %{"error" => "Invalid email or password"}
      refute get_session(conn, :user_token)
      refute Liripip.Repo.get_by(Liripip.Accounts.UserToken, user_id: user.id)
    end
  end

  describe "DELETE /users/log-out" do
    test "logs the user out", %{conn: conn, user: user} do
      conn = conn |> log_in_user(user) |> delete(~p"/users/log-out")
      assert redirected_to(conn) == ~p"/"
      refute get_session(conn, :user_token)
      assert Phoenix.Flash.get(conn.assigns.flash, :info) =~ "Logged out successfully"
    end

    test "succeeds even if the user is not logged in", %{conn: conn} do
      conn = delete(conn, ~p"/users/log-out")
      assert redirected_to(conn) == ~p"/"
      refute get_session(conn, :user_token)
      assert Phoenix.Flash.get(conn.assigns.flash, :info) =~ "Logged out successfully"
    end
  end
end
