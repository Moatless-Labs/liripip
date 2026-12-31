defmodule LiripipWeb.UserSessionController do
  use LiripipWeb, :controller

  alias Liripip.Accounts
  alias LiripipWeb.{UserAuth, Visitor, Wait}

  def create(conn, %{"_action" => "registered"} = params) do
    create(conn, params, "Welcome to Liripip!")
  end

  def create(conn, params) do
    create(conn, params, "Welcome back!")
  end

  defp create(conn, %{"user" => user_params}, info) do
    %{"email" => email, "password" => password} = user_params

    case Accounts.log_in(email, password, Visitor.id(conn)) do
      {:ok, user} ->
        conn
        |> put_flash(:info, info)
        |> UserAuth.log_in_user(user, user_params)

      {:error, :invalid_credentials} ->
        # In order to prevent user enumeration attacks, don't disclose whether the email is registered.
        conn
        |> put_flash(:error, "Invalid email or password")
        |> put_flash(:email, String.slice(email, 0, 160))
        |> redirect(to: ~p"/users/log-in")

      {:error, {:rate_limited, seconds}} ->
        conn
        |> put_status(:too_many_requests)
        |> put_resp_header("retry-after", to_string(seconds))
        |> render(:too_many_attempts, wait: Wait.in_words(seconds))
    end
  end

  def update_password(conn, %{"user" => user_params}) do
    user = conn.assigns.current_scope.user
    true = Accounts.sudo_mode?(user)
    {:ok, {user, expired_tokens}} = Accounts.update_user_password(user, user_params)

    # disconnect all existing LiveViews with old sessions
    UserAuth.disconnect_sessions(expired_tokens)

    conn
    |> put_session(:user_return_to, ~p"/users/settings")
    |> put_flash(:info, "Password updated successfully!")
    # The new session starts now, not when the old one did
    |> UserAuth.log_in_user(%{user | authenticated_at: nil}, user_params)
  end

  def delete(conn, _params) do
    conn
    |> put_flash(:info, "Logged out successfully.")
    |> UserAuth.log_out_user()
  end
end
