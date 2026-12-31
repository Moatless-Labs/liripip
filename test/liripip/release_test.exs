defmodule Liripip.ReleaseTest do
  use Liripip.DataCase, async: true

  import ExUnit.CaptureIO
  import Liripip.AccountsFixtures

  alias Liripip.{Accounts, Release}

  defp printed_password(output) do
    [_, password] = Regex.run(~r/Password: (\S+)/, output)
    password
  end

  test "create_user/2 prints a password that works" do
    email = unique_user_email()
    output = capture_io(fn -> Release.create_user(email, "Asia/Seoul") end)

    assert %{timezone: "Asia/Seoul", confirmed_at: %DateTime{}} =
             Accounts.get_user_by_email_and_password(email, printed_password(output))
  end

  test "create_user/2 explains what is wrong" do
    user = user_fixture()

    assert capture_io(fn -> assert Release.create_user(user.email) == :error end) =~
             "email has already been taken"

    assert capture_io(fn -> assert Release.create_user("a@b.c", "Mars") == :error end) =~
             "Unknown timezone"
  end

  test "reset_password/1 replaces the password and ends sessions" do
    user = unconfirmed_user_fixture()
    session = Accounts.generate_user_session_token(user)
    output = capture_io(fn -> Release.reset_password(user.email) end)

    assert Accounts.get_user_by_email_and_password(user.email, printed_password(output))
    refute Accounts.get_user_by_email_and_password(user.email, valid_user_password())
    refute Accounts.get_user_by_session_token(session)
    refute Liripip.Repo.reload(user).confirmed_at
  end

  test "reset_password/1 reports an unknown address" do
    assert capture_io(fn -> assert Release.reset_password("no@example.com") == :error end) =~
             "No account"
  end
end
