defmodule Liripip.Accounts.UserNotifierTest do
  # Not async: mail settings are global, and the reset email is sent from
  # another process, which needs the shared sandbox.
  use Liripip.DataCase, async: false

  import ExUnit.CaptureLog
  import Liripip.AccountsFixtures

  alias Liripip.Accounts
  alias Liripip.Accounts.UserNotifier

  setup do
    user = user_fixture()
    config = Application.fetch_env!(:liripip, Liripip.Mailer)
    on_exit(fn -> Application.put_env(:liripip, Liripip.Mailer, config) end)
    break_mail(:connection_refused)
    %{user: user}
  end

  defp break_mail(error) do
    Application.put_env(:liripip, Liripip.Mailer,
      adapter: Liripip.BrokenMailAdapter,
      password: "smtp-secret",
      error: error
    )
  end

  test "a password reset that can't be sent is logged, but looks like any other", %{user: user} do
    log =
      capture_log(fn ->
        assert :ok = Accounts.request_password_reset(user.email, "visitor", &"/reset/#{&1}")

        for pid <- Task.Supervisor.children(Liripip.TaskSupervisor) do
          ref = Process.monitor(pid)
          assert_receive {:DOWN, ^ref, :process, ^pid, _reason}, 1000
        end
      end)

    assert log =~ "Could not send the email"
    assert log =~ "Reset your Liripip password"
    assert log =~ "connection_refused"
  end

  test "an email change that can't be sent is logged once", %{user: user} do
    log =
      capture_log(fn ->
        attrs = %{"email" => unique_user_email()}
        assert {:error, :not_sent} = Accounts.request_email_change(user, attrs, &"/confirm/#{&1}")
      end)

    assert [_, _] = String.split(log, "Could not send")
  end

  test "the log has no address, link or password", %{user: user} do
    address = String.upcase(user.email)
    break_mail({:permanent_failure, "550 <#{address}>: mailbox unavailable"})

    log =
      capture_log(fn ->
        UserNotifier.deliver_reset_password_instructions(user, "/reset/secret-token")
      end)

    assert log =~ "550 <[recipient]>: mailbox unavailable"
    refute log =~ ~r/#{Regex.escape(user.email)}/i
    refute log =~ "secret-token"
    refute log =~ "smtp-secret"
  end
end
