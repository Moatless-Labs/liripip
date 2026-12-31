defmodule LiripipWeb.ConnCase do
  @moduledoc """
  This module defines the test case to be used by
  tests that require setting up a connection.

  Such tests rely on `Phoenix.ConnTest` and also
  import other functionality to make it easier
  to build common data structures and query the data layer.

  Finally, if the test case interacts with the database,
  we enable the SQL sandbox, so changes done to the database
  are reverted at the end of every test. If you are using
  PostgreSQL, you can even run database tests asynchronously
  by setting `use LiripipWeb.ConnCase, async: true`, although
  this option is not recommended for other databases.
  """

  use ExUnit.CaseTemplate

  using do
    quote do
      # The default endpoint for testing
      @endpoint LiripipWeb.Endpoint

      use LiripipWeb, :verified_routes

      # Import conveniences for testing with connections
      import Plug.Conn
      import Phoenix.ConnTest
      import LiripipWeb.ConnCase
    end
  end

  setup tags do
    Liripip.DataCase.setup_sandbox(tags)
    {:ok, conn: build_visitor()}
  end

  @doc """
  A connection from an address of its own, so that tests don't use up each
  other's attempts at logging in.
  """
  def build_visitor do
    n = System.unique_integer([:positive])
    address = {10, n |> div(65_536) |> rem(256), n |> div(256) |> rem(256), rem(n, 256)}
    peer_data = %{address: address, port: 1234, ssl_cert: nil}
    Plug.Test.put_peer_data(Phoenix.ConnTest.build_conn(), peer_data)
  end

  @doc """
  Setup helper that registers and logs in users.

      setup :register_and_log_in_user

  It stores an updated connection and a registered user in the
  test context.
  """
  def register_and_log_in_user(%{conn: conn} = context) do
    user = Liripip.AccountsFixtures.user_fixture()
    scope = Liripip.Accounts.Scope.for_user(user)

    opts =
      context
      |> Map.take([:token_authenticated_at])
      |> Enum.into([])

    %{conn: log_in_user(conn, user, opts), user: user, scope: scope}
  end

  @doc """
  Setup helper that registers a user and logs them in to the API.
  """
  def register_and_log_in_device(%{conn: conn}) do
    user = Liripip.AccountsFixtures.user_fixture()
    token = Liripip.AccountsFixtures.device_token_fixture(user)
    %{conn: use_token(conn, token), user: user, scope: Liripip.Accounts.Scope.for_user(user)}
  end

  @doc """
  Sends the token along with API requests.
  """
  def use_token(conn, token),
    do: Plug.Conn.put_req_header(conn, "authorization", "Bearer #{token}")

  @doc """
  Logs the given `user` into the `conn`.

  It returns an updated `conn`.
  """
  def log_in_user(conn, user, opts \\ []) do
    token = Liripip.Accounts.generate_user_session_token(user)

    maybe_set_token_authenticated_at(token, opts[:token_authenticated_at])

    conn
    |> Phoenix.ConnTest.init_test_session(%{})
    |> Plug.Conn.put_session(:user_token, token)
  end

  defp maybe_set_token_authenticated_at(_token, nil), do: nil

  defp maybe_set_token_authenticated_at(token, authenticated_at) do
    Liripip.AccountsFixtures.override_token_authenticated_at(token, authenticated_at)
  end
end
