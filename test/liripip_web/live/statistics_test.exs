defmodule LiripipWeb.StatisticsTest do
  use LiripipWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Liripip.AccountsFixtures
  import Liripip.HabitsFixtures

  alias Liripip.Habits
  alias LiripipWeb.HabitLive.Format

  setup :register_and_log_in_user

  # Done on each of these days, counted back from today
  defp habit_done(scope, name, [first | rest]) do
    habit = habit_fixture(scope, name: name, days_ago: first)

    for days_ago <- rest do
      day = Date.add(Habits.today(scope), -days_ago)
      {:ok, _} = Habits.complete_habit(scope, habit, %{completed_on: day})
    end

    habit
  end

  describe "of one habit" do
    test "are linked from its details", %{conn: conn, scope: scope} do
      habit = habit_done(scope, "Oven", [50, 40, 15])
      {:ok, lv, _html} = live(conn, ~p"/")
      lv |> element("#tile-#{habit.id}") |> render_click()

      {:ok, lv, _html} =
        lv
        |> element("#details-#{habit.id} a", "Statistics")
        |> render_click()
        |> follow_redirect(conn)

      assert has_element?(lv, "#average", "every 17.5 days")
      assert has_element?(lv, "#on-time", "1 of 2")
      assert has_element?(lv, "#overdue-note", "5 days overdue")
      today = Habits.today(scope)
      assert has_element?(lv, "#gap-#{Date.add(today, -15)}", "15 days late")
      assert has_element?(lv, "#gap-#{Date.add(today, -40)}", "On time")
      assert has_element?(lv, "#gaps", "First time")

      {:ok, _} = Habits.complete_habit(scope, habit)
      assert has_element?(lv, "#on-time", "1 of 3")
      refute has_element?(lv, "#overdue-note")
    end

    test "need a second completion", %{conn: conn, scope: scope} do
      {:ok, lv, _html} = live(conn, ~p"/habits/#{habit_fixture(scope)}/statistics")
      assert has_element?(lv, "#not-enough-history", "Not enough history yet")
      refute has_element?(lv, "#summary")
      refute has_element?(lv, "#gaps")
    end

    test "show gaps in the archive without counting them", %{conn: conn, scope: scope} do
      habit = habit_done(scope, "Mow", [40, 0])

      Liripip.Repo.insert!(%Habits.ArchivePeriod{
        habit_id: habit.id,
        archived_on: Date.add(Habits.today(scope), -30),
        restored_on: Date.add(Habits.today(scope), -1)
      })

      {:ok, lv, _html} = live(conn, ~p"/habits/#{habit}/statistics")
      assert has_element?(lv, "#not-enough-history")
      assert has_element?(lv, "#gaps", "Archived")
      refute has_element?(lv, "#gaps", "late")
    end

    test "are available from the archive", %{conn: conn, scope: scope} do
      habit = habit_done(scope, "Mow", [40, 0])
      {:ok, _} = Habits.archive_habit(scope, habit)
      {:ok, lv, _html} = live(conn, ~p"/habits/archived")

      {:ok, lv, _html} =
        lv |> element("#archived-#{habit.id} a") |> render_click() |> follow_redirect(conn)

      assert has_element?(lv, "#archived-note")
      assert has_element?(lv, "#on-time", "0 of 1")
    end

    test "show twenty gaps at first", %{conn: conn, scope: scope} do
      habit = habit_done(scope, "Daily", Enum.to_list(25..0//-1))
      {:ok, lv, _html} = live(conn, ~p"/habits/#{habit}/statistics")
      first = "#gap-#{Date.add(Habits.today(scope), -24)}"
      refute has_element?(lv, first)
      refute has_element?(lv, "#gaps", "First time")
      lv |> element("#show-older") |> render_click()
      assert has_element?(lv, first)
      assert has_element?(lv, "#gaps", "First time")
      refute has_element?(lv, "#show-older")
    end

    test "can't be reached for other people's or deleted habits", %{conn: conn, scope: scope} do
      theirs = habit_fixture(user_scope_fixture())
      assert {:error, {:live_redirect, %{to: "/"}}} = live(conn, ~p"/habits/#{theirs}/statistics")

      habit = habit_fixture(scope)
      {:ok, lv, _html} = live(conn, ~p"/habits/#{habit}/statistics")
      {:ok, _} = Habits.delete_habit(scope, habit)
      assert_redirect(lv, "/")
    end
  end

  describe "of all habits" do
    test "explain themselves when empty", %{conn: conn, scope: scope} do
      habit_fixture(user_scope_fixture())
      {:ok, lv, _html} = live(conn, ~p"/statistics")
      assert has_element?(lv, "#no-statistics")
      refute has_element?(lv, "#months")
      {:ok, tiles, _html} = live(conn, ~p"/")
      refute has_element?(tiles, "#statistics-link")

      habit_fixture(scope)
      assert has_element?(tiles, "#statistics-link")
      assert has_element?(lv, "#none-neglected")
      month = Date.beginning_of_month(Habits.today(scope))
      assert has_element?(lv, "#month-#{month}", "1")
    end

    test "name the neglected habits and link to them", %{conn: conn, scope: scope} do
      habit = habit_done(scope, "Oven", [60, 40, 20, 12])
      {:ok, lv, _html} = live(conn, ~p"/statistics")
      assert has_element?(lv, "#neglected-explanation")
      assert has_element?(lv, "#neglected-#{habit.id}", "Late 3 of 4 times")

      assert {:error, {:live_redirect, %{to: to}}} =
               lv |> element("#neglected-#{habit.id} a") |> render_click()

      assert to == ~p"/habits/#{habit}/statistics"
    end
  end

  test "both pages move on when the day changes", %{conn: conn, scope: scope} do
    habit = habit_done(scope, "Oven", [60, 40, 20, 12])
    {:ok, one, _html} = live(conn, ~p"/habits/#{habit}/statistics")
    {:ok, all, _html} = live(conn, ~p"/statistics")
    yesterday = Date.add(Habits.today(scope), -1)

    # Pretend the pages were loaded yesterday, before the habit was overdue
    set_assigns(one, today: yesterday, habit: %{habit | urgency: %{habit.urgency | days_left: 0}})
    set_assigns(all, today: yesterday, neglected: [])

    send(one.pid, :check_day)
    send(all.pid, :check_day)
    assert has_element?(one, "#overdue-note", "2 days overdue")
    assert has_element?(all, "#neglected-#{habit.id}")
  end

  defp set_assigns(lv, assigns) do
    :sys.replace_state(lv.pid, fn state ->
      update_in(state.socket, &Phoenix.Component.assign(&1, assigns))
    end)
  end

  test "averages use the unit of the habit, or a smaller one" do
    for {days, unit, words} <- [
          {1.0, :day, "every day"},
          {0.96, :day, "every day"},
          {12.34, :day, "every 12.3 days"},
          {122.0, :month, "every 4 months"},
          {30.0, :month, "every month"},
          {10.0, :month, "every 1.4 weeks"},
          {3.0, :year, "every 3 days"},
          {500.0, :year, "every 1.4 years"}
        ],
        do: assert(Format.average(days, unit) == words)
  end
end
