defmodule Liripip.Accounts.DevicesTest do
  use Liripip.DataCase, async: true

  import Liripip.AccountsFixtures

  alias Liripip.Accounts
  alias Liripip.Accounts.UserToken

  setup do
    %{user: user_fixture(), visitor: make_ref()}
  end

  defp attrs(user, attrs \\ %{}) do
    Map.merge(
      %{"email" => user.email, "password" => valid_user_password(), "device_name" => "Phone"},
      attrs
    )
  end

  defp used(days_ago) do
    at = DateTime.add(DateTime.utc_now(:second), -days_ago, :day)
    Repo.update_all(UserToken, set: [last_used_at: at])
  end

  test "logging in returns a token that is stored hashed", %{user: user, visitor: visitor} do
    {:ok, token} = Accounts.log_in_device(attrs(user, %{"device_name" => " My phone "}), visitor)

    assert {found, %{device_name: "My phone"} = device} = Accounts.get_user_and_device(token)
    assert found.id == user.id
    assert device.token != Base.url_decode64!(token, padding: false)
    # What is in the database is of no use as a token
    refute Accounts.get_user_and_device(Base.url_encode64(device.token, padding: false))
    # Nor does it work on the website
    refute Accounts.get_user_by_session_token(device.token)
  end

  test "mistakes don't count as failed logins", %{user: user, visitor: visitor} do
    for wrong <- [%{"device_name" => " "}, %{"password" => 1}, %{"email" => nil}], _ <- 1..20 do
      assert {:error, %Ecto.Changeset{action: :insert, errors: [_]}} =
               Accounts.log_in_device(attrs(user, wrong), visitor)
    end

    long = attrs(user, %{"device_name" => String.duplicate("x", 101)})
    assert {:error, %{errors: [device_name: _]}} = Accounts.log_in_device(long, visitor)

    for _ <- 1..10 do
      assert Accounts.log_in_device(attrs(user, %{"password" => "wrong"}), visitor) ==
               {:error, :invalid_credentials}
    end

    assert {:error, {:rate_limited, _}} = Accounts.log_in_device(attrs(user), visitor)
    # The website counts along
    assert {:error, {:rate_limited, _}} =
             Accounts.log_in(user.email, valid_user_password(), make_ref())
  end

  test "a device stays logged in while it is used", %{user: user, visitor: visitor} do
    {:ok, token} = Accounts.log_in_device(attrs(user), visitor)
    used(89)
    assert {_user, _device} = Accounts.get_user_and_device(token)
    assert [%{last_used_at: last_used_at}] = Accounts.list_devices(user)
    assert DateTime.diff(DateTime.utc_now(), last_used_at) < 60

    used(91)
    refute Accounts.get_user_and_device(token)
    assert Accounts.list_devices(user) == []

    # Expired ones are cleaned up at the next login
    {:ok, _} = Accounts.log_in_device(attrs(user), visitor)
    assert Repo.aggregate(UserToken, :count) == 1
  end

  test "devices can only be logged out by their owner", %{user: user, visitor: visitor} do
    {:ok, token} = Accounts.log_in_device(attrs(user), visitor)
    [device] = Accounts.list_devices(user)
    other = user_fixture()
    assert Accounts.list_devices(other) == []

    :ok = Accounts.log_out_device(other, device.id)
    assert Accounts.get_user_and_device(token)
    for _ <- 1..2, do: assert(Accounts.log_out_device(user, device.id) == :ok)
    refute Accounts.get_user_and_device(token)
  end

  test "changing the password logs out all devices", %{user: user, visitor: visitor} do
    {:ok, token} = Accounts.log_in_device(attrs(user), visitor)
    {:ok, _} = Accounts.update_user_password(user, %{password: "a brand new one"})
    refute Accounts.get_user_and_device(token)
  end

  test "the old password is of no use if it changes during the login", context do
    %{user: user, visitor: visitor} = context
    change_password_during_login(user)
    assert Accounts.log_in_device(attrs(user), visitor) == {:error, :invalid_credentials}
    assert_received :password_changed
    assert Accounts.list_devices(user) == []
  end

  test "nonsense isn't a token" do
    for token <- ["", "oops", "%%%", String.duplicate("a", 43)],
        do: refute(Accounts.get_user_and_device(token))
  end
end
