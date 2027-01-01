defmodule LiripipWeb.OneOffTest do
  use LiripipWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Liripip.HabitsFixtures

  alias Liripip.Habits

  setup :register_and_log_in_user

  defp habit_form(lv, params), do: form(lv, "#habit-form", habit: params)

  defp choose(lv, kind), do: lv |> habit_form(%{kind: kind}) |> render_change()

  defp pin(lv, habit), do: lv |> element("#tile-#{habit.id}") |> render_click()

  describe "adding" do
    test "asks for a due date instead of an interval", %{conn: conn, scope: scope} do
      {:ok, lv, _html} = live(conn, ~p"/habits/new")
      assert has_element?(lv, "#kind-interval[checked]")
      refute has_element?(lv, "#habit_due_on")

      choose(lv, "once")
      assert has_element?(lv, "#kind-once[checked]")
      refute has_element?(lv, "#habit_interval_count")
      refute has_element?(lv, "#habit_last_completed_on")

      lv |> habit_form(%{name: "Roll over", due_on: ""}) |> render_submit()
      assert has_element?(lv, "#habit-form", "can't be blank")

      today = Habits.today(scope)
      due_on = Date.add(today, 30)
      lv |> habit_form(%{name: "Roll over", due_on: due_on}) |> render_submit()
      assert_patch(lv, ~p"/")
      assert [%{kind: :once, due_on: ^due_on} = habit] = Habits.list_habits(scope, today)
      assert has_element?(lv, "#tile-#{habit.id}", "30 days left")
      assert has_element?(lv, "#details-#{habit.id}", "Not yet")
    end

    test "going back to repeating fills in the interval again", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/habits/new")
      choose(lv, "once")
      choose(lv, "interval")
      assert has_element?(lv, "#habit_interval_count[value='1']")
      assert has_element?(lv, "#habit_interval_unit option[value='month'][selected]")
      assert has_element?(lv, "#habit_last_completed_on[value]")
      refute has_element?(lv, "#habit_due_on")
    end
  end

  test "the due date can be changed, but not the kind", %{conn: conn, scope: scope} do
    habit = one_off_fixture(scope, added_ago: 5, due_in: -2)
    {:ok, lv, _html} = live(conn, ~p"/habits/#{habit}/edit")
    refute has_element?(lv, "#kind")
    due_on = scope |> Habits.today() |> Date.add(3)
    lv |> habit_form(%{due_on: due_on}) |> render_submit()
    assert has_element?(lv, "#tile-#{habit.id}", "3 days left")
  end

  test "the details only offer what applies", %{conn: conn, scope: scope} do
    habit = one_off_fixture(scope)
    {:ok, lv, _html} = live(conn, ~p"/")
    pin(lv, habit)
    refute has_element?(lv, "#history-toggle")
    refute has_element?(lv, "#details-#{habit.id} a", "Statistics")
    assert has_element?(lv, "#details-#{habit.id} a", "Edit")
  end

  test "leaves the grid when done, until that is undone", %{conn: conn, scope: scope} do
    habit = one_off_fixture(scope)
    {:ok, lv, _html} = live(conn, ~p"/")
    refute has_element?(lv, "#done-link")
    render_hook(lv, "complete", %{id: habit.id})
    refute has_element?(lv, ".tile")
    assert has_element?(lv, "#done-link")

    lv |> element("#undo button") |> render_click()
    assert has_element?(lv, "#tile-#{habit.id}")
    refute has_element?(lv, "#done-link")
  end

  test "can have been done on an earlier day", %{conn: conn, scope: scope} do
    habit = one_off_fixture(scope)
    yesterday = scope |> Habits.today() |> Date.add(-1)
    {:ok, lv, _html} = live(conn, ~p"/")
    pin(lv, habit)
    lv |> form("#completion-form", completion: %{completed_on: yesterday}) |> render_submit()
    refute has_element?(lv, ".tile")
    assert [%{last_completed_on: ^yesterday}] = Habits.list_done_habits(scope)
  end

  test "finished items can be reopened and deleted", %{conn: conn, scope: scope} do
    {:ok, lv, _html} = live(conn, ~p"/habits/done")
    assert has_element?(lv, "#no-done-items")

    [first, second] = for name <- ~w(First Second), do: one_off_fixture(scope, name: name)
    for item <- [first, second], do: {:ok, _} = Habits.complete_habit(scope, item)
    assert has_element?(lv, "#done-#{first.id}", "First")

    lv |> element("#done-#{first.id} button", "Reopen") |> render_click()
    refute has_element?(lv, "#done-#{first.id}")
    assert [%{name: "First"}] = Habits.list_habits(scope, Habits.today(scope))

    lv |> element("#done-#{second.id} button", "Delete") |> render_click()
    assert has_element?(lv, "#no-done-items")
  end

  test "are listed in the archive without statistics", %{conn: conn, scope: scope} do
    [open, done] = for name <- ~w(Open Done), do: one_off_fixture(scope, name: name)
    {:ok, _} = Habits.complete_habit(scope, done)
    for item <- [open, done], do: {:ok, _} = Habits.archive_habit(scope, item)

    {:ok, lv, _html} = live(conn, ~p"/habits/archived")
    assert has_element?(lv, "#archived-#{open.id}", "Once, due")
    assert has_element?(lv, "#archived-#{done.id}", "Once, done")
    refute has_element?(lv, "#archived-habits a", "Statistics")

    assert {:error, {:live_redirect, %{to: "/"}}} = live(conn, ~p"/habits/#{open}/statistics")
  end

  test "restoring says where the item went", %{conn: conn, scope: scope} do
    [open, done] = for name <- ~w(Open Finished), do: one_off_fixture(scope, name: name)
    {:ok, _} = Habits.complete_habit(scope, done)
    for item <- [open, done], do: {:ok, _} = Habits.archive_habit(scope, item)
    {:ok, lv, _html} = live(conn, ~p"/habits/archived")

    for {item, place} <- [{open, "back with your habits"}, {done, "back under Done"}] do
      lv |> element("#archived-#{item.id} button", "Restore") |> render_click()
      assert has_element?(lv, "#flash-info", "#{item.name} is #{place}")
    end
  end
end
