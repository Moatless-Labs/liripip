defmodule LiripipWeb.ArchivedHabitsTest do
  use LiripipWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Liripip.AccountsFixtures
  import Liripip.HabitsFixtures

  alias Liripip.{Habits, Repo}

  setup :register_and_log_in_user

  defp archived_fixture(scope, attrs) do
    {:ok, habit} = Habits.archive_habit(scope, habit_fixture(scope, attrs))
    habit
  end

  test "is linked from the habits when there is something in it", %{conn: conn, scope: scope} do
    {:ok, lv, _html} = live(conn, ~p"/")
    refute has_element?(lv, "#archived-link")
    archived_fixture(scope, name: "Mow the lawn")
    assert has_element?(lv, "#archived-link")
    refute has_element?(lv, ".tile")

    {:ok, lv, _html} =
      lv |> element("#archived-link") |> render_click() |> follow_redirect(conn)

    assert has_element?(lv, "#archived-habits li", "Mow the lawn")
  end

  test "explains itself when empty", %{conn: conn} do
    archived_fixture(user_scope_fixture(), name: "Not mine")
    {:ok, lv, _html} = live(conn, ~p"/habits/archived")
    assert has_element?(lv, "#no-archived-habits")
  end

  test "restoring brings the tile back, also in other tabs", %{conn: conn, scope: scope} do
    habit = archived_fixture(scope, name: "Mow the lawn", days_ago: 12)
    {:ok, tiles, _html} = live(conn, ~p"/")
    {:ok, lv, _html} = live(conn, ~p"/habits/archived")

    assert lv |> element("#archived-#{habit.id} button", "Restore") |> render_click() =~
             "Mow the lawn is back"

    assert has_element?(lv, "#no-archived-habits")
    assert has_element?(tiles, "#tile-#{habit.id}", "2 days overdue")
  end

  test "deleting asks first and is permanent", %{conn: conn, scope: scope} do
    habit = archived_fixture(scope, name: "Mow the lawn")
    {:ok, lv, _html} = live(conn, ~p"/habits/archived")
    lv |> element("#archived-#{habit.id} button[data-confirm]", "Delete") |> render_click()
    assert has_element?(lv, "#no-archived-habits")
    refute Repo.reload(habit)
  end

  test "says when a habit is gone, and ignores other people's", %{conn: conn} do
    theirs = archived_fixture(user_scope_fixture(), name: "Not mine")
    {:ok, lv, _html} = live(conn, ~p"/habits/archived")
    assert render_click(lv, "restore", %{"id" => theirs.id}) =~ "restored or deleted"
    render_click(lv, "delete", %{"id" => theirs.id})
    assert Repo.reload(theirs).archived_at
  end
end
