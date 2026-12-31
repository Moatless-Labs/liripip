defmodule LiripipWeb.API.TokenControllerTest do
  use LiripipWeb.ConnCase, async: true

  import Liripip.AccountsFixtures

  setup do
    user = user_fixture()

    %{
      user: user,
      attrs: %{email: user.email, password: valid_user_password(), device_name: "Phone"}
    }
  end

  # As an app sends it, unlike the parameters of other tests
  defp post_json(conn, path, body) do
    conn
    |> put_req_header("content-type", "application/json")
    |> post(path, if(is_binary(body), do: body, else: Jason.encode!(body)))
  end

  test "the server can be recognized without logging in", %{conn: conn} do
    assert %{"data" => %{"name" => "Liripip", "version" => version}} =
             conn |> get(~p"/api/v1") |> json_response(200)

    assert version == to_string(Application.spec(:liripip, :vsn))
  end

  test "unknown addresses get JSON", %{conn: conn} do
    for method <- [:get, :post, :delete] do
      conn = dispatch(conn, @endpoint, method, "/api/v1/nope/1")
      assert json_response(conn, 404) == %{"errors" => %{"detail" => "Not Found"}}
    end
  end

  test "logging in and out", %{conn: conn, attrs: attrs} do
    assert %{"data" => %{"token" => token}} =
             conn |> post_json(~p"/api/v1/tokens", attrs) |> json_response(201)

    device = use_token(conn, token)
    assert device |> delete(~p"/api/v1/tokens/current") |> response(204)
    refused = delete(device, ~p"/api/v1/tokens/current")
    assert %{"errors" => %{"detail" => _}} = json_response(refused, 401)
    assert get_resp_header(refused, "www-authenticate") == ["Bearer"]
  end

  test "anything but a valid token is refused", %{conn: conn, user: user} do
    token = device_token_fixture(user)

    for header <- ["", "Bearer", "Bearer ", "Bearer oops", "Basic #{token}", token] do
      conn = conn |> put_req_header("authorization", header) |> delete(~p"/api/v1/tokens/current")
      assert json_response(conn, 401)
    end

    assert conn |> delete(~p"/api/v1/tokens/current") |> json_response(401)
    # The session of the website doesn't count
    assert conn |> log_in_user(user) |> delete(~p"/api/v1/tokens/current") |> json_response(401)

    lowercase = put_req_header(conn, "authorization", "bearer #{token}")
    assert lowercase |> delete(~p"/api/v1/tokens/current") |> response(204)
  end

  test "mistakes are explained", %{conn: conn, attrs: attrs} do
    login = fn body, status ->
      conn |> post_json(~p"/api/v1/tokens", body) |> json_response(status) |> Map.fetch!("errors")
    end

    assert login.(%{}, 422) ==
             Map.new(~w(email password device_name), &{&1, ["can't be blank"]})

    assert login.([1], 422)["email"]
    assert login.(%{attrs | email: 1}, 422) == %{"email" => ["is invalid"]}
    assert login.(%{attrs | password: "wrong"}, 401)["detail"] == "Invalid email or password"
    assert login.(%{attrs | email: "a@b.c"}, 401)["detail"] == "Invalid email or password"
    assert login.(%{attrs | device_name: "a\0b"}, 400)["detail"] =~ "null characters"
  end

  test "too many attempts are refused", %{conn: conn, attrs: attrs} do
    wrong = %{attrs | password: "wrong"}
    for _ <- 1..10, do: assert(conn |> post_json(~p"/api/v1/tokens", wrong) |> json_response(401))
    conn = post_json(conn, ~p"/api/v1/tokens", attrs)
    assert json_response(conn, 429)["errors"]["detail"] =~ "Try again in 5 minutes."
    assert [seconds] = get_resp_header(conn, "retry-after")
    assert String.to_integer(seconds) in 1..300
  end
end
