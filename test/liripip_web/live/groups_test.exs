defmodule LiripipWeb.GroupsTest do
  use LiripipWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Liripip.AccountsFixtures
  import Liripip.HabitsFixtures

  alias Liripip.Habits

  setup :register_and_log_in_user

  describe "the sections" do
    test "only have names when a group is in use", %{conn: conn, scope: scope} do
      habit_fixture(scope, name: "Loose")
      kitchen = group_fixture(scope, "Kitchen")
      {:ok, lv, _html} = live(conn, ~p"/")
      assert has_element?(lv, "#ungrouped .tile", "Loose")
      refute has_element?(lv, ".section-name")
      refute has_element?(lv, "#group-#{kitchen.id}")

      habit_fixture(scope, name: "Oven", group_id: kitchen.id)
      assert has_element?(lv, "#group-#{kitchen.id} .section-name", "Kitchen")
      assert has_element?(lv, "#group-#{kitchen.id} .tile", "Oven")
      refute has_element?(lv, "#group-#{kitchen.id} .tile", "Loose")
      assert has_element?(lv, "#ungrouped .section-name", "Ungrouped")
    end

    test "follow the order of the groups, with the rest last", %{conn: conn, scope: scope} do
      [kitchen, health] = for name <- ~w(Kitchen Health), do: group_fixture(scope, name)
      habit_fixture(scope, name: "Loose", days_ago: 30)
      habit_fixture(scope, group_id: health.id, days_ago: 20)
      habit_fixture(scope, name: "Fresh", group_id: kitchen.id)
      habit_fixture(scope, name: "Late", group_id: kitchen.id, days_ago: 11)
      {:ok, lv, _html} = live(conn, ~p"/")
      assert texts(lv, ".section-name") == ~w(Kitchen Health Ungrouped)
      assert texts(lv, "#group-#{kitchen.id} .tile-name") == ~w(Late Fresh)

      {:ok, _} = Habits.move_group(scope, health, :up)
      assert texts(lv, ".section-name") == ~w(Health Kitchen Ungrouped)
      {:ok, _} = Habits.put_sort(scope, "name")
      assert texts(lv, "#group-#{kitchen.id} .tile-name") == ~w(Fresh Late)
    end

    test "disappear with their last active habit", %{conn: conn, scope: scope} do
      kitchen = group_fixture(scope, "Kitchen")
      oven = habit_fixture(scope, group_id: kitchen.id)
      habit_fixture(scope)
      {:ok, lv, _html} = live(conn, ~p"/")
      {:ok, archived} = Habits.archive_habit(scope, oven)
      refute has_element?(lv, "#group-#{kitchen.id}")
      {:ok, _} = Habits.restore_habit(scope, archived)
      assert has_element?(lv, "#group-#{kitchen.id} #habit-#{oven.id}")
    end
  end

  defp texts(lv, selector) do
    lv
    |> render()
    |> LazyHTML.from_document()
    |> LazyHTML.query(selector)
    |> Enum.map(&(&1 |> LazyHTML.text() |> String.trim()))
  end

  describe "the habit form" do
    test "offers only the person's own groups", %{conn: conn, scope: scope} do
      kitchen = group_fixture(scope, "Kitchen")
      theirs = group_fixture(user_scope_fixture(), "Health")
      {:ok, lv, _html} = live(conn, ~p"/habits/new")
      assert has_element?(lv, "#habit_group_id option[value='#{kitchen.id}']", "Kitchen")
      refute has_element?(lv, "#habit_group_id option[value='#{theirs.id}']")
    end

    test "adds a habit to a new group", %{conn: conn, scope: scope} do
      {:ok, lv, _html} = live(conn, ~p"/habits/new")
      refute has_element?(lv, "#habit_new_group_name")
      lv |> form("#habit-form", habit: %{name: "Oven", group_id: "new"}) |> render_change()
      assert has_element?(lv, "#habit_group_id option[value=new][selected]")

      lv |> form("#habit-form", habit: %{new_group_name: "Kitchen"}) |> render_submit()
      assert_patch(lv, ~p"/")
      assert [%{name: "Kitchen", habit_count: 1}] = Habits.list_groups(scope)
    end

    test "moves a habit between groups and out of them", %{conn: conn, scope: scope} do
      [kitchen, health] = for name <- ~w(Kitchen Health), do: group_fixture(scope, name)
      habit = habit_fixture(scope, group_id: kitchen.id)

      for group_id <- [health.id, nil] do
        {:ok, lv, _html} = live(conn, ~p"/habits/#{habit}/edit")
        lv |> form("#habit-form", habit: %{group_id: group_id}) |> render_submit()
        assert Liripip.Repo.reload(habit).group_id == group_id
      end
    end

    test "keeps the new group's name when it is taken", %{conn: conn, scope: scope} do
      group_fixture(scope, "Kitchen")
      habit = habit_fixture(scope)
      {:ok, lv, _html} = live(conn, ~p"/habits/#{habit}/edit")
      lv |> form("#habit-form", habit: %{group_id: "new"}) |> render_change()

      assert lv
             |> form("#habit-form", habit: %{new_group_name: "kitchen"})
             |> render_submit() =~ "You already have a group with this name."

      assert has_element?(lv, "#habit_new_group_name[value=kitchen]")

      # Choosing the existing one instead drops the name
      lv |> form("#habit-form", habit: %{group_id: ""}) |> render_change()
      refute has_element?(lv, "#habit_new_group_name")
    end

    test "asks for a name when it was sent without one", %{conn: conn, scope: scope} do
      habit = habit_fixture(scope)
      {:ok, lv, _html} = live(conn, ~p"/habits/#{habit}/edit")
      lv |> form("#habit-form", habit: %{group_id: "new"}) |> render_submit()
      assert has_element?(lv, "#habit-form", "can't be blank")
      assert Habits.list_groups(scope) == []
    end

    test "says when the chosen group was just deleted", %{conn: conn, scope: scope} do
      group = group_fixture(scope, "Kitchen")
      habit = habit_fixture(scope)
      {:ok, lv, _html} = live(conn, ~p"/habits/#{habit}/edit")
      {:ok, _} = Habits.delete_group(scope, group)
      params = %{"habit" => %{"name" => "Oven", "group_id" => "#{group.id}"}}
      assert render_submit(lv, "save", params) =~ "This group was deleted."
    end
  end
end
