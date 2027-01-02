defmodule Liripip.RemindersTest do
  # Not async: mail settings are global, and reminders are sent from other
  # processes, which need the shared sandbox.
  use Liripip.DataCase, async: false

  import Liripip.AccountsFixtures

  alias Liripip.{Accounts, Reminders}

  @morning ~U[2027-03-01 06:00:00Z]

  setup do
    %{scope: user_scope_fixture()}
  end

  defp turn_on(scope, attrs \\ %{}, now \\ @morning) do
    {:ok, reminder} =
      Reminders.save_reminder(scope, Map.merge(%{enabled: true, hour: 8}, attrs), now)

    reminder
  end

  describe "save_reminder/3" do
    test "reminders are off until they are turned on", %{scope: scope} do
      assert %{enabled: false, hour: 8, next_at: nil} = Reminders.get_reminder(scope)
      turn_on(scope, %{hour: 9})

      assert %{enabled: true, hour: 9, next_at: ~U[2027-03-01 09:00:00Z]} =
               Reminders.get_reminder(scope)
    end

    test "turning them off keeps the hour", %{scope: scope} do
      turn_on(scope, %{hour: 9})
      {:ok, _} = Reminders.save_reminder(scope, %{enabled: false})
      assert %{enabled: false, hour: 9, next_at: nil} = Reminders.get_reminder(scope)
    end

    test "needs a real hour", %{scope: scope} do
      for hour <- [-1, 24, nil, "noon"] do
        assert {:error, %Ecto.Changeset{}} =
                 Reminders.save_reminder(scope, %{enabled: true, hour: hour})
      end
    end

    test "needs a confirmed address, but can always be turned off" do
      scope = user_scope_fixture(unconfirmed_user_fixture())
      assert {:error, :unavailable} = Reminders.save_reminder(scope, %{enabled: true})
      assert {:ok, _} = Reminders.save_reminder(scope, %{enabled: false})
    end

    test "needs an installation with email", %{scope: scope} do
      Application.put_env(:liripip, :mail_enabled, false)
      on_exit(fn -> Application.put_env(:liripip, :mail_enabled, true) end)
      assert {:error, :unavailable} = Reminders.save_reminder(scope, %{enabled: true})
    end
  end

  test "the reminder stays at the same hour in another timezone", %{scope: scope} do
    turn_on(scope)
    {:ok, _} = Accounts.update_user_timezone(scope.user, %{timezone: "Asia/Kolkata"})

    next_at = Reminders.get_reminder(scope).next_at
    assert %{hour: 8, minute: 0} = DateTime.shift_zone!(next_at, "Asia/Kolkata")
  end

  test "changing the timezone leaves a reminder that is off alone", %{scope: scope} do
    {:ok, _} = Reminders.save_reminder(scope, %{enabled: false})
    {:ok, _} = Accounts.update_user_timezone(scope.user, %{timezone: "Asia/Kolkata"})
    assert %{enabled: false, next_at: nil} = Reminders.get_reminder(scope)
  end

  test "turn_off/1 only affects the given user", %{scope: scope} do
    other = user_scope_fixture()
    for scope <- [scope, other], do: turn_on(scope)

    assert :ok = Reminders.turn_off(scope.user.id)
    assert %{enabled: false, next_at: nil} = Reminders.get_reminder(scope)
    assert %{enabled: true} = Reminders.get_reminder(other)
  end
end
