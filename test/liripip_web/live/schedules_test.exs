defmodule LiripipWeb.SchedulesTest do
  use LiripipWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Liripip.HabitsFixtures

  alias Liripip.Habits
  alias Liripip.Habits.Habit
  alias LiripipWeb.HabitLive.Format

  setup :register_and_log_in_user

  defp habit_form(lv, params), do: form(lv, "#habit-form", habit: params)
  defp choose(lv, params), do: lv |> habit_form(params) |> render_change()
  defp pin(lv, habit), do: lv |> element("#tile-#{habit.id}") |> render_click()

  defp fields(lv) do
    for field <- ~w(on_weekday on_day on_week on_month interval_count last_completed_on),
        has_element?(lv, "#habit_#{field}"),
        do: field
  end

  test "the form asks for what each schedule needs", %{conn: conn, scope: scope} do
    {:ok, lv, _html} = live(conn, ~p"/habits/new")
    choose(lv, %{kind: "schedule"})
    assert fields(lv) == ~w(on_day)

    for {schedule, fields} <- [
          {"weekly", ~w(on_weekday)},
          {"monthly_weekday", ~w(on_weekday on_week)},
          {"yearly", ~w(on_day on_month)},
          {"monthly", ~w(on_day)}
        ] do
      choose(lv, %{schedule: schedule})
      assert fields(lv) == fields
    end

    lv |> habit_form(%{name: "Pay rent"}) |> render_submit()
    assert has_element?(lv, "#schedule", "can't be blank")

    choose(lv, %{on_day: "30"})
    assert has_element?(lv, "#short-months")
    lv |> habit_form(%{on_day: "31"}) |> render_submit()
    assert_patch(lv, ~p"/")
    assert [habit] = Habits.list_habits(scope, Habits.today(scope))
    assert has_element?(lv, "#details-#{habit.id}", "Every month on the last day")
    assert has_element?(lv, "#details-#{habit.id}", "Not yet")
  end

  test "a habit can change to a schedule and back", %{conn: conn, scope: scope} do
    habit = habit_fixture(scope, days_ago: 3)
    {:ok, lv, _html} = live(conn, ~p"/habits/#{habit}/edit")
    refute has_element?(lv, "#kind-once")
    choose(lv, %{kind: "schedule"})
    choose(lv, %{schedule: "weekly"})
    lv |> habit_form(%{on_weekday: "2"}) |> render_submit()
    assert has_element?(lv, "#details-#{habit.id}", "Every Tuesday")

    {:ok, lv, _html} = live(conn, ~p"/habits/#{habit}/edit")
    assert has_element?(lv, "#kind-schedule[checked]")
    assert has_element?(lv, "#habit_on_weekday option[value='2'][selected]")
    choose(lv, %{kind: "interval"})
    # It is known when it was last done
    assert fields(lv) == ~w(interval_count)
    lv |> habit_form(%{interval_count: "2"}) |> render_submit()
    assert has_element?(lv, "#details-#{habit.id}", "Every 2 months")
  end

  test "going back to what a habit had doesn't change it", %{conn: conn, scope: scope} do
    interval = habit_fixture(scope)
    schedule = scheduled_fixture(scope, schedule: :weekly, on_weekday: 2)

    for {habit, other} <- [{interval, "schedule"}, {schedule, "interval"}] do
      {:ok, lv, _html} = live(conn, ~p"/habits/#{habit}/edit")
      choose(lv, %{kind: other})
      choose(lv, %{kind: to_string(habit.kind)})
      lv |> element("#habit-form") |> render_submit()
      assert_patch(lv, ~p"/")
      saved = Habits.get_habit(scope, habit.id, Habits.today(scope))
      assert Format.interval(saved) == Format.interval(habit)
    end
  end

  test "a form that is behind saves what it shows", %{conn: conn, scope: scope} do
    habit = scheduled_fixture(scope, schedule: :weekly, on_weekday: 2)
    {:ok, lv, _html} = live(conn, ~p"/habits/#{habit}/edit")
    {:ok, _} = Habits.update_habit(scope, habit, %{schedule: "monthly", on_day: 31})
    choose(lv, %{schedule: "monthly_weekday"})
    lv |> habit_form(%{on_week: "1"}) |> render_submit()
    assert has_element?(lv, "#details-#{habit.id}", "Every month on the first Tuesday")

    {:ok, lv, _html} = live(conn, ~p"/habits/#{habit}/edit")
    {:ok, _} = Habits.delete_habit(scope, habit)
    lv |> element("#habit-form") |> render_submit()
    assert_patch(lv, ~p"/")
    assert has_element?(lv, "#flash-error")
  end

  test "an interval asks for the last time if there is none", %{conn: conn, scope: scope} do
    habit = scheduled_fixture(scope)
    {:ok, lv, _html} = live(conn, ~p"/habits/#{habit}/edit")
    choose(lv, %{kind: "interval"})
    today = Habits.today(scope)
    assert has_element?(lv, "#habit_last_completed_on[value='#{today}']")
    last = Date.add(today, -5)
    lv |> habit_form(%{last_completed_on: last}) |> render_submit()
    assert %{last_completed_on: ^last} = Habits.get_habit(scope, habit.id, today)
  end

  test "the details tell how many dates were missed", %{conn: conn, scope: scope} do
    weekly = [schedule: :weekly, on_weekday: 1]
    today = Habits.today(scope)
    one = scheduled_fixture(scope, weekly ++ [scheduled_on: Date.add(today, -7)])
    two = scheduled_fixture(scope, weekly ++ [scheduled_on: Date.add(today, -14)])
    {:ok, lv, _html} = live(conn, ~p"/")
    refute has_element?(lv, "#details-#{one.id}", "missed")
    assert has_element?(lv, "#details-#{two.id}", "2 dates missed")
    render_hook(lv, "complete", %{id: two.id})
    refute has_element?(lv, "#details-#{two.id}", "missed")
  end

  test "the only completion can be removed", %{conn: conn, scope: scope} do
    habit = scheduled_fixture(scope)
    {:ok, completion} = Habits.complete_habit(scope, habit)
    {:ok, lv, _html} = live(conn, ~p"/")
    pin(lv, habit)
    assert has_element?(lv, "#details-#{habit.id} a", "Statistics")
    lv |> element("#history-toggle") |> render_click()
    refute has_element?(lv, "#only-completion")
    lv |> element("#completion-#{completion.id} button") |> render_click()
    assert has_element?(lv, "#no-completions")
    refute has_element?(lv, "#details-#{habit.id} a", "Statistics")
  end

  test "statistics compare with the schedule", %{conn: conn, scope: scope} do
    habit = scheduled_fixture(scope)
    today = Habits.today(scope)

    for days_ago <- [60, 30],
        do:
          {:ok, _} =
            Habits.complete_habit(scope, habit, %{completed_on: Date.add(today, -days_ago)})

    {:ok, lv, _html} = live(conn, ~p"/habits/#{habit}/statistics")
    assert has_element?(lv, "#summary", "Every month on the last day")
    assert has_element?(lv, "#average", "every month")
  end

  test "the archive describes them", %{conn: conn, scope: scope} do
    {:ok, habit} = Habits.archive_habit(scope, scheduled_fixture(scope))
    {:ok, lv, _html} = live(conn, ~p"/habits/archived")
    assert has_element?(lv, "#archived-#{habit.id}", "Every month on the last day, not done yet")
    refute has_element?(lv, "#archived-#{habit.id} a")
  end

  test "schedules in words" do
    for {fields, words} <- [
          {[schedule: :weekly, on_weekday: 7], "Every Sunday"},
          {[schedule: :monthly, on_day: 1], "Every month on the 1st"},
          {[schedule: :monthly, on_day: 12], "Every month on the 12th"},
          {[schedule: :monthly, on_day: 22], "Every month on the 22nd"},
          {[schedule: :monthly_weekday, on_week: 1, on_weekday: 1],
           "Every month on the first Monday"},
          {[schedule: :monthly_weekday, on_week: 5, on_weekday: 5],
           "Every month on the last Friday"},
          {[schedule: :yearly, on_month: 4, on_day: 15], "Every April 15"}
        ],
        do: assert(Format.interval(struct!(Habit, [kind: :schedule] ++ fields)) == words)
  end
end
