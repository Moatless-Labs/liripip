defmodule Liripip.RemindersTest do
  # Not async: mail settings are global, and reminders are sent from other
  # processes, which need the shared sandbox.
  use Liripip.DataCase, async: false

  import ExUnit.CaptureLog
  import Liripip.AccountsFixtures
  import Swoosh.TestAssertions

  alias Liripip.{Accounts, Habits, Reminders}

  @morning ~U[2026-03-01 06:00:00Z]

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

      assert %{enabled: true, hour: 9, next_at: ~U[2026-03-01 09:00:00Z]} =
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

  test "a page from before another change saves the timezone it shows", %{scope: scope} do
    {:ok, old} = Accounts.update_user_timezone(scope.user, %{timezone: "Europe/Copenhagen"})
    turn_on(scope)
    {:ok, _} = Accounts.update_user_timezone(old, %{timezone: "Asia/Kolkata"})
    {:ok, _} = Accounts.update_user_timezone(old, %{timezone: "Europe/Copenhagen"})

    assert Repo.reload!(old).timezone == "Europe/Copenhagen"
    next_at = Reminders.get_reminder(scope).next_at
    assert %{hour: 8, minute: 0} = DateTime.shift_zone!(next_at, "Europe/Copenhagen")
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

  describe "send_due/2" do
    setup :set_swoosh_global

    @eight ~U[2026-03-01 08:00:01Z]

    defp send_due(now), do: Reminders.send_due(LiripipWeb.ReminderLinks, now)

    # Due every 10 days, so on March 1 if last done 10 days before
    defp habit(scope, name, days_ago) do
      {:ok, habit} =
        Habits.create_habit(scope, %{
          name: name,
          interval_count: 10,
          interval_unit: :day,
          last_completed_on: Date.add(~D[2026-03-01], -days_ago)
        })

      habit
    end

    # Of all emails so far, which are sent in no particular order
    defp recipients(found \\ []) do
      receive do
        {:email, %{to: [{_name, address}]}} -> recipients([address | found])
      after
        0 -> Enum.sort(found)
      end
    end

    defp break_mail(settings \\ []) do
      config = Application.fetch_env!(:liripip, Liripip.Mailer)
      settings = [adapter: Liripip.BrokenMailAdapter] ++ settings
      Application.put_env(:liripip, Liripip.Mailer, settings)
      on_exit(fn -> Application.put_env(:liripip, Liripip.Mailer, config) end)
      config
    end

    # These tests are in the past, because habits can't be done in the future
    setup %{scope: scope} do
      {:ok, _} = Accounts.update_user_timezone(scope.user, %{timezone: "Etc/UTC"})
      :ok
    end

    test "lists what is due, the most urgent first", %{scope: scope} do
      habit(scope, "Water the plants", 10)
      habit(scope, "Clean the oven", 13)
      habit(scope, "Not yet", 9)
      {:ok, _} = Habits.archive_habit(scope, habit(scope, "Put away", 20))
      turn_on(scope)
      send_due(@eight)

      assert_email_sent(fn email ->
        assert email.to == [{"", scope.user.email}]
        assert email.subject == "2 habits are due"

        assert email.text_body =~
                 "- Clean the oven (3 days overdue)\n- Water the plants (due today)\n"

        refute email.text_body =~ "Not yet"
        refute email.text_body =~ "Put away"

        [turn_off] = Regex.run(~r"http\S+/reminders/turn-off/\S+", email.text_body)
        assert email.headers["List-Unsubscribe"] == "<#{turn_off}>"

        assert {:ok, id} =
                 turn_off |> Path.basename() |> LiripipWeb.ReminderLinks.verify_turn_off()

        assert id == scope.user.id
      end)
    end

    test "sends one email a day, and none before the hour", %{scope: scope} do
      habit(scope, "Water the plants", 10)
      turn_on(scope)

      send_due(~U[2026-03-01 07:45:01Z])
      refute_email_sent()

      send_due(@eight)
      assert_email_sent(subject: "1 habit is due")

      send_due(@eight)
      send_due(~U[2026-03-01 08:15:01Z])
      refute_email_sent()

      send_due(~U[2026-03-02 08:00:01Z])
      assert_email_sent(subject: "1 habit is due")
    end

    test "choosing a later hour after the email doesn't send another", %{scope: scope} do
      habit(scope, "Water the plants", 10)
      turn_on(scope)
      send_due(@eight)
      assert_email_sent()

      for enabled <- [false, true], do: turn_on(scope, %{enabled: enabled, hour: 9}, @eight)
      send_due(~U[2026-03-01 09:00:01Z])
      refute_email_sent()
    end

    test "sends nothing when nothing is due", %{scope: scope} do
      habit(scope, "Water the plants", 9)
      turn_on(scope)
      send_due(@eight)
      refute_email_sent()
      assert Reminders.get_reminder(scope).next_at == ~U[2026-03-02 08:00:00Z]
    end

    test "sends nothing to addresses that are no longer confirmed", %{scope: scope} do
      habit(scope, "Water the plants", 10)
      turn_on(scope)
      scope.user |> Ecto.Changeset.change(confirmed_at: nil) |> Repo.update!()
      send_due(@eight)
      refute_email_sent()
      assert Reminders.get_reminder(scope).next_at == ~U[2026-03-02 08:00:00Z]
    end

    test "is later the same day if the server was down, but not the next day", %{scope: scope} do
      habit(scope, "Water the plants", 10)
      turn_on(scope)
      send_due(~U[2026-03-01 15:30:00Z])
      assert_email_sent()

      # Down all of March 2, and back before the hour on March 3
      send_due(~U[2026-03-03 07:00:00Z])
      refute_email_sent()
      send_due(~U[2026-03-03 08:00:01Z])
      assert_email_sent()
    end

    test "several copies at the same time send one email each", %{scope: scope} do
      scopes = [scope | for(_ <- 1..5, do: user_scope_fixture())]

      for scope <- scopes do
        habit(scope, "Water the plants", 10)
        turn_on(scope)
      end

      1..4 |> Enum.map(fn _ -> Task.async(fn -> send_due(@eight) end) end) |> Task.await_many()
      assert recipients() == scopes |> Enum.map(& &1.user.email) |> Enum.sort()
    end

    test "tries again if sending fails", %{scope: scope} do
      habit(scope, "Water the plants", 10)
      turn_on(scope)
      config = break_mail()

      assert capture_log(fn -> send_due(@eight) end) =~ "Could not send the email"

      Application.put_env(:liripip, Liripip.Mailer, config)
      send_due(~U[2026-03-01 08:15:01Z])
      assert_email_sent()
      send_due(~U[2026-03-01 08:30:01Z])
      refute_email_sent()
    end

    test "tries again after a crash, without the address in the log", %{scope: scope} do
      habit(scope, "Water the plants", 10)
      turn_on(scope)
      config = break_mail(crash: true)

      log = capture_log(fn -> send_due(@eight) end)
      assert log =~ "crashed"
      refute log =~ scope.user.email

      Application.put_env(:liripip, Liripip.Mailer, config)
      send_due(~U[2026-03-01 08:15:01Z])
      assert_email_sent()
    end

    test "a mail server that hangs is left alone until the next check", %{scope: scope} do
      scopes = [scope | for(_ <- 1..5, do: user_scope_fixture())]

      for scope <- scopes do
        habit(scope, "Water the plants", 10)
        turn_on(scope)
      end

      config = break_mail(hang: true)

      log =
        capture_log(fn ->
          Reminders.send_due(LiripipWeb.ReminderLinks, @eight, send_timeout: 50)
        end)

      # Only those that were sent at the same time
      assert log |> String.split("was stopped: :timeout") |> length() == 1 + 4

      Application.put_env(:liripip, Liripip.Mailer, config)
      send_due(~U[2026-03-01 08:15:01Z])
      assert recipients() == scopes |> Enum.map(& &1.user.email) |> Enum.sort()
    end

    test "gives up after three hours, until the next day", %{scope: scope} do
      habit(scope, "Water the plants", 10)
      turn_on(scope)
      config = break_mail()

      log =
        capture_log(fn ->
          for quarter <- 0..20, do: send_due(DateTime.add(@eight, 15 * quarter, :minute))
        end)

      assert log |> String.split("Could not send the email") |> length() == 1 + 13
      assert log =~ "Gave up"

      Application.put_env(:liripip, Liripip.Mailer, config)
      send_due(~U[2026-03-02 08:00:01Z])
      assert_email_sent()
    end

    test "gives up at midnight", %{scope: scope} do
      habit(scope, "Water the plants", 10)
      turn_on(scope, %{hour: 23})
      config = break_mail()

      for minute <- [0, 15, 30, 45] do
        log =
          capture_log(fn -> send_due(DateTime.new!(~D[2026-03-01], Time.new!(23, minute, 1))) end)

        assert log =~ "Could not send the email"
        refute log =~ "Gave up"
      end

      Application.put_env(:liripip, Liripip.Mailer, config)
      assert capture_log(fn -> send_due(~U[2026-03-02 00:00:01Z]) end) =~ "after 4 attempts"
      refute_email_sent()

      assert %{next_at: ~U[2026-03-02 23:00:00Z], failures: 0} = Reminders.get_reminder(scope)
    end

    test "saving the settings keeps today's retry", %{scope: scope} do
      habit(scope, "Water the plants", 10)
      turn_on(scope)
      config = break_mail()
      capture_log(fn -> send_due(@eight) end)
      turn_on(scope, %{hour: 7}, ~U[2026-03-01 08:05:00Z])

      Application.put_env(:liripip, Liripip.Mailer, config)
      send_due(~U[2026-03-01 08:15:01Z])
      assert_email_sent()
      assert Reminders.get_reminder(scope).next_at == ~U[2026-03-02 07:00:00Z]
    end

    test "choosing an hour later today replaces the retry", %{scope: scope} do
      habit(scope, "Water the plants", 10)
      turn_on(scope)
      break_mail()
      capture_log(fn -> send_due(@eight) end)
      turn_on(scope, %{hour: 20}, ~U[2026-03-01 08:05:00Z])
      assert %{next_at: ~U[2026-03-01 20:00:00Z], failures: 0} = Reminders.get_reminder(scope)
    end

    test "a failed email doesn't turn reminders on again", %{scope: scope} do
      habit(scope, "Water the plants", 10)
      turn_on(scope)
      break_mail()
      capture_log(fn -> send_due(@eight) end)
      Reminders.turn_off(scope.user.id)
      capture_log(fn -> send_due(~U[2026-03-01 08:15:01Z]) end)
      assert %{enabled: false, next_at: nil} = Reminders.get_reminder(scope)
    end
  end
end
