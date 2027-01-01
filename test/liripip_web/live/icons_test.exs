defmodule LiripipWeb.IconsTest do
  use LiripipWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Liripip.HabitsFixtures

  alias Liripip.{Habits, Repo}

  setup :register_and_log_in_user

  defp search(lv, query), do: lv |> element("#icon-search") |> render_change(%{query: query})
  defp choice(name), do: "#icons input[type=radio][value='#{name}']"

  defp count(lv),
    do:
      lv |> render() |> LazyHTML.from_fragment() |> LazyHTML.query("#icons input") |> Enum.count()

  test "can be chosen for a new habit", %{conn: conn, scope: scope} do
    {:ok, lv, _html} = live(conn, ~p"/habits/new")
    refute has_element?(lv, "#icons")
    lv |> form("#habit-form", habit: %{name: "Call mom"}) |> render_change()
    lv |> element("#icon-toggle", "Choose an icon") |> render_click()
    assert has_element?(lv, choice("phone") <> "[aria-label='phone']")
    assert has_element?(lv, "#{choice("")}[checked]")

    lv |> form("#habit-form", habit: %{icon: "phone"}) |> render_change()
    assert has_element?(lv, "#{choice("phone")}[checked]")
    # What was already filled in stays
    assert has_element?(lv, "#habit_name[value='Call mom']")

    lv |> element("#icon-toggle", "Hide icons") |> render_click()
    assert has_element?(lv, "#icon-toggle .habit-icon")
    lv |> form("#habit-form") |> render_submit()
    assert has_element?(lv, ".tile .habit-icon[aria-hidden]")
    assert [%{icon: "phone", name: "Call mom"}] = Habits.list_habits(scope, Habits.today(scope))
  end

  test "can be changed and removed", %{conn: conn, scope: scope} do
    habit = habit_fixture(scope, icon: "phone")
    {:ok, lv, _html} = live(conn, ~p"/habits/#{habit}/edit")
    lv |> element("#icon-toggle", "Change icon") |> render_click()

    # The choice survives a search that doesn't find it
    search(lv, "water")
    refute has_element?(lv, choice("phone"))
    lv |> form("#habit-form", habit: %{name: "Call dad"}) |> render_submit()
    assert %{icon: "phone", name: "Call dad"} = Repo.reload(habit)

    {:ok, lv, _html} = live(conn, ~p"/habits/#{habit}/edit")
    lv |> element("#icon-toggle") |> render_click()
    lv |> form("#habit-form", habit: %{icon: ""}) |> render_submit()
    assert %{icon: nil} = Repo.reload(habit)
    refute has_element?(lv, ".tile .habit-icon")
  end

  test "can be searched, and are shown in parts", %{conn: conn} do
    {:ok, lv, _html} = live(conn, ~p"/habits/new")
    lv |> element("#icon-toggle") |> render_click()
    first = count(lv)
    lv |> element("#more-icons") |> render_click()
    assert count(lv) == 2 * (first - 1) + 1

    search(lv, "haircut")
    assert has_element?(lv, choice("scissors"))
    refute has_element?(lv, "#more-icons")
    # Not choosing any is always possible
    assert count(lv) == 2

    search(lv, "xyz")
    assert has_element?(lv, "#no-icons", "No icons match.")
    search(lv, "")
    assert count(lv) == first
  end

  test "that were dropped leave the habit as it is", %{conn: conn, scope: scope} do
    habit = habit_fixture(scope)
    habit |> Ecto.Changeset.change(icon: "dropped") |> Repo.update!()
    {:ok, lv, _html} = live(conn, ~p"/")
    assert has_element?(lv, "#tile-#{habit.id}", habit.name)
    refute has_element?(lv, ".habit-icon")

    {:ok, lv, _html} = live(conn, ~p"/habits/#{habit}/edit")
    lv |> form("#habit-form", habit: %{name: "Renamed"}) |> render_submit()
    assert has_element?(lv, "#tile-#{habit.id}", "Renamed")
  end

  test "that were renamed are still chosen", %{conn: conn, scope: scope} do
    habit =
      scope |> habit_fixture() |> Ecto.Changeset.change(icon: "help-circle") |> Repo.update!()

    {:ok, lv, _html} = live(conn, ~p"/habits/#{habit}/edit")
    lv |> element("#icon-toggle") |> render_click()
    search(lv, "circle question mark")
    assert has_element?(lv, "#{choice("circle-question-mark")}[checked]")
  end

  # The browser mixes up choices that it can't tell apart
  test "have ids of their own", %{conn: conn} do
    {:ok, lv, _html} = live(conn, ~p"/habits/new")
    lv |> element("#icon-toggle") |> render_click()
    search(lv, "search")
    assert has_element?(lv, "#icon-option-search #icon-radio-search[value='search']")
  end

  test "that don't exist are refused", %{conn: conn} do
    {:ok, lv, _html} = live(conn, ~p"/habits/new")
    params = %{name: "a", icon: "nope", interval_count: 1, interval_unit: "day"}

    assert render_submit(lv, "save", %{
             "habit" => Map.new(params, fn {k, v} -> {to_string(k), v} end)
           }) =~ "is not a known icon"

    # A late event of icons that were closed
    render_change(lv, "search_icons", %{"query" => "a"})
    render_click(lv, "more_icons", %{})
    refute has_element?(lv, "#icons")
  end

  test "are shown in the archive", %{conn: conn, scope: scope} do
    {:ok, _} = Habits.archive_habit(scope, habit_fixture(scope, icon: "phone"))
    {:ok, lv, _html} = live(conn, ~p"/habits/archived")
    assert has_element?(lv, "#archived-habits h2 .habit-icon")
  end
end
