defmodule LiripipWeb.API.HabitControllerTest do
  use LiripipWeb.ConnCase, async: true

  import Liripip.AccountsFixtures
  import Liripip.HabitsFixtures

  alias Liripip.{Habits, Repo}

  setup :register_and_log_in_device

  defp data(conn, status \\ 200), do: conn |> json_response(status) |> Map.fetch!("data")
  defp errors(conn, status), do: conn |> json_response(status) |> Map.fetch!("errors")
  defp names(conn), do: conn |> data() |> Enum.map(& &1["name"])

  test "all of it needs a token", %{scope: scope} do
    habit = habit_fixture(scope)

    for {method, path} <- [
          get: ~p"/api/v1/habits",
          post: ~p"/api/v1/habits",
          get: ~p"/api/v1/habits/#{habit}",
          patch: ~p"/api/v1/habits/#{habit}",
          delete: ~p"/api/v1/habits/#{habit}",
          post: ~p"/api/v1/habits/#{habit}/archive",
          post: ~p"/api/v1/habits/#{habit}/restore",
          put: ~p"/api/v1/sort",
          get: ~p"/api/v1/groups"
        ],
        do: assert(build_conn() |> dispatch(@endpoint, method, path) |> json_response(401))
  end

  test "lists habits with everything that a tile shows", %{conn: conn, scope: scope} do
    today = Habits.today(scope)
    group = group_fixture(scope, "Kitchen")
    fresh = habit_fixture(scope, name: "Fresh")
    late = habit_fixture(scope, name: "Late", days_ago: 15, group_id: group.id)
    habit_fixture(user_scope_fixture(), name: "Not mine")

    list = get(conn, ~p"/api/v1/habits")
    assert [first, second] = data(list)
    assert %{"today" => date, "sort" => "urgency"} = json_response(list, 200)
    assert date == Date.to_iso8601(today)

    assert first == %{
             "id" => late.id,
             "name" => "Late",
             "description" => nil,
             "icon" => nil,
             "type" => "interval",
             "interval_count" => 10,
             "interval_unit" => "day",
             "schedule" => nil,
             "on_weekday" => nil,
             "on_day" => nil,
             "on_week" => nil,
             "on_month" => nil,
             "group_id" => group.id,
             "archived_at" => nil,
             "last_done_on" => today |> Date.add(-15) |> Date.to_iso8601(),
             "due_on" => today |> Date.add(-5) |> Date.to_iso8601(),
             "days_left" => -5,
             "progress" => 1.5,
             "color" => LiripipWeb.HabitLive.TileColor.hex(1.5)
           }

    assert %{"progress" => +0.0, "days_left" => 10, "group_id" => nil} = second
    assert conn |> get(~p"/api/v1/habits/#{fresh}") |> data() == second
  end

  test "creates habits", %{conn: conn, scope: scope} do
    today = Habits.today(scope)
    attrs = %{name: "Oven", interval_count: 3, interval_unit: "month"}
    created = post(conn, ~p"/api/v1/habits", attrs)
    assert %{"id" => id, "name" => "Oven", "days_left" => left} = data(created, 201)
    assert left > 80
    assert get_resp_header(created, "location") == ["/api/v1/habits/#{id}"]

    earlier = Map.put(attrs, :last_done_on, Date.add(today, -7))
    assert %{"last_done_on" => date} = conn |> post(~p"/api/v1/habits", earlier) |> data(201)
    assert date == today |> Date.add(-7) |> Date.to_iso8601()
  end

  test "explains mistakes for each field", %{conn: conn, scope: scope} do
    assert %{"name" => [_], "interval_count" => [_], "interval_unit" => [_]} =
             conn |> post(~p"/api/v1/habits", %{}) |> errors(422)

    attrs = %{name: "Oven", interval_count: 3, interval_unit: "month"}
    theirs = group_fixture(user_scope_fixture(), "Kitchen")

    for {field, value, message} <- [
          {:description, String.duplicate("a", 2001), "should be at most 2000 character(s)"},
          {:description, ["a"], "is invalid"},
          {:icon, "nope", "is not a known icon"},
          {:icon, 5, "is invalid"},
          {:interval_count, 0, "must be greater than 0"},
          {:interval_unit, "decade", "is invalid"},
          {:name, %{a: 1}, "is invalid"},
          {:group_id, theirs.id, "This group was deleted."},
          {:group_id, 10 ** 30, "This group was deleted."},
          {:last_done_on, Date.add(Habits.today(scope), 1), "can't be in the future"},
          {:last_done_on, "yesterday", "is invalid"}
        ] do
      conn = post(conn, ~p"/api/v1/habits", Map.put(attrs, field, value))
      assert errors(conn, 422) == %{to_string(field) => [message]}
    end

    assert Habits.list_habits(scope, Habits.today(scope)) == []
  end

  test "changes only what is sent", %{conn: conn, scope: scope} do
    group = group_fixture(scope, "Kitchen")
    habit = habit_fixture(scope, name: "Oven", days_ago: 3)
    params = %{group_id: group.id, last_done_on: "2020-01-01", user_id: 0}
    assert changed = conn |> patch(~p"/api/v1/habits/#{habit}", params) |> data()
    assert %{"name" => "Oven", "days_left" => 7} = changed
    assert changed["group_id"] == group.id

    assert %{"group_id" => nil} =
             conn |> patch(~p"/api/v1/habits/#{habit}", %{group_id: nil}) |> data()

    assert %{"name" => [_]} =
             conn |> patch(~p"/api/v1/habits/#{habit}", %{name: ""}) |> errors(422)
  end

  test "descriptions can be added, kept and removed", %{conn: conn} do
    text = "Ask for Sam.\nhttps://salon.example.com/book"
    attrs = %{name: "Haircut", interval_count: 6, interval_unit: "week", description: text}

    assert %{"id" => id, "description" => ^text} =
             conn |> post(~p"/api/v1/habits", attrs) |> data(201)

    change = &(conn |> patch(~p"/api/v1/habits/#{id}", &1) |> data() |> Map.fetch!("description"))
    assert change.(%{name: "Get a haircut"}) == text
    assert change.(%{description: nil}) == nil
  end

  test "icons can be chosen, and get their current name", %{conn: conn, scope: scope} do
    habit = habit_fixture(scope)
    change = &(conn |> patch(~p"/api/v1/habits/#{habit}", &1) |> data() |> Map.fetch!("icon"))
    assert change.(%{icon: "phone"}) == "phone"
    assert change.(%{name: "Call mom"}) == "phone"
    assert change.(%{icon: "help-circle"}) == "circle-question-mark"
    assert change.(%{icon: nil}) == nil

    # Saved before it was renamed or dropped
    for {saved, answered} <- [{"help-circle", "circle-question-mark"}, {"dropped", "dropped"}] do
      habit |> Ecto.Changeset.change(icon: saved) |> Repo.update!()
      assert conn |> get(~p"/api/v1/habits/#{habit}") |> data() |> Map.fetch!("icon") == answered
    end
  end

  test "archives, restores and deletes", %{conn: conn, scope: scope} do
    habit = habit_fixture(scope, name: "Mow")

    for _ <- 1..2 do
      archived = conn |> post(~p"/api/v1/habits/#{habit}/archive") |> data()
      assert archived["archived_at"]
    end

    assert conn |> get(~p"/api/v1/habits") |> names() == []
    assert conn |> get(~p"/api/v1/habits?archived=true") |> names() == ["Mow"]
    assert conn |> get(~p"/api/v1/habits/#{habit}") |> data()

    assert %{"detail" => "This habit is archived. Restore it first."} =
             conn |> patch(~p"/api/v1/habits/#{habit}", %{name: "x"}) |> errors(409)

    for _ <- 1..2 do
      restored = conn |> post(~p"/api/v1/habits/#{habit}/restore") |> data()
      assert restored["archived_at"] == nil
    end

    assert conn |> delete(~p"/api/v1/habits/#{habit}") |> response(204)
    assert conn |> delete(~p"/api/v1/habits/#{habit}") |> errors(404)
  end

  test "other people's habits look like ones that don't exist", %{conn: conn} do
    theirs = habit_fixture(user_scope_fixture())
    missing = conn |> get(~p"/api/v1/habits/0") |> errors(404)

    for id <- [theirs.id, "abc", "1x", "-1", "9999999999999999999999"],
        {method, path} <- [
          get: "/api/v1/habits/#{id}",
          patch: "/api/v1/habits/#{id}",
          delete: "/api/v1/habits/#{id}",
          post: "/api/v1/habits/#{id}/archive",
          post: "/api/v1/habits/#{id}/restore"
        ],
        do:
          assert(
            conn |> dispatch(@endpoint, method, path, %{name: "x"}) |> errors(404) == missing
          )

    assert %{archived_at: nil, name: "Water the plants"} = Repo.reload(theirs)
  end

  test "changes the order, also on the website", %{conn: conn, scope: scope} do
    habit_fixture(scope, name: "b", days_ago: 5)
    habit_fixture(scope, name: "a")
    assert conn |> get(~p"/api/v1/habits") |> names() == ~w(b a)
    assert conn |> put(~p"/api/v1/sort", %{sort: "name"}) |> data() == %{"sort" => "name"}
    assert conn |> get(~p"/api/v1/habits") |> names() == ~w(a b)
    assert Habits.get_sort(scope) == :name

    for params <- [%{sort: "color"}, %{}],
        do: assert(%{"sort" => [_]} = conn |> put(~p"/api/v1/sort", params) |> errors(422))
  end

  test "lists groups in their order", %{conn: conn, scope: scope} do
    [_kitchen, health] = for name <- ~w(Kitchen Health), do: group_fixture(scope, name)
    group_fixture(user_scope_fixture(), "Not mine")
    {:ok, _} = Habits.move_group(scope, health, :up)
    assert conn |> get(~p"/api/v1/groups") |> names() == ~w(Health Kitchen)
  end

  test "changes are broadcast to open pages", %{conn: conn, scope: scope} do
    habit = habit_fixture(scope)
    Habits.subscribe(scope)
    conn |> patch(~p"/api/v1/habits/#{habit}", %{name: "Renamed"}) |> data()
    assert_receive :habits_changed
  end

  test "things to do once have a due date of their own", %{conn: conn, scope: scope} do
    today = Habits.today(scope)
    due_on = today |> Date.add(10) |> Date.to_iso8601()
    create = &post(conn, ~p"/api/v1/habits", &1)

    assert errors(create.(%{type: "twice", name: "A"}), 422)["type"] == ["is invalid"]
    assert errors(create.(%{type: "once", name: "A"}), 422) == %{"due_on" => ["can't be blank"]}

    assert %{"id" => id, "due_on" => ^due_on, "last_done_on" => nil, "progress" => +0.0} =
             habit = data(create.(%{type: "once", name: "Renew", due_on: due_on}), 201)

    assert %{"type" => "once", "interval_count" => nil, "interval_unit" => nil} = habit

    # Sending back what isn't changed, or doesn't belong to it, does nothing
    later = today |> Date.add(20) |> Date.to_iso8601()
    assert conn |> patch(~p"/api/v1/habits/#{id}", %{type: "interval"}) |> errors(422)
    changes = %{habit | "due_on" => later, "interval_count" => 3}
    changed = conn |> patch(~p"/api/v1/habits/#{id}", changes) |> data()
    assert %{"due_on" => ^later, "type" => "once", "interval_count" => nil} = changed

    done = &post(conn, ~p"/api/v1/habits/#{id}/completions", %{done_on: &1})
    assert %{"progress" => +0.0} = data(done.(today), 201)
    assert data(done.(today), 200)
    assert errors(done.(Date.add(today, -1)), 409)["detail"]
    assert conn |> get(~p"/api/v1/habits") |> names() == []
    assert conn |> get(~p"/api/v1/habits?done=true") |> names() == ["Renew"]

    undo = delete(conn, ~p"/api/v1/habits/#{id}/completions/#{Date.to_iso8601(today)}")
    assert data(undo)["last_done_on"] == nil
    assert conn |> get(~p"/api/v1/habits") |> names() == ["Renew"]
    assert conn |> get(~p"/api/v1/habits?done=true") |> names() == []
  end

  test "habits can follow a schedule", %{conn: conn, scope: scope} do
    create = &post(conn, ~p"/api/v1/habits", Map.merge(%{type: "schedule", name: "Rent"}, &1))
    assert errors(create.(%{schedule: "weekly"}), 422) == %{"on_weekday" => ["can't be blank"]}

    assert %{"id" => id, "type" => "schedule", "last_done_on" => nil, "due_on" => due_on} =
             habit = data(create.(%{schedule: "monthly", on_day: 31}), 201)

    assert %{"schedule" => "monthly", "on_day" => 31, "on_weekday" => nil} = habit
    today = Habits.today(scope)
    assert due_on == today |> Date.end_of_month() |> Date.to_iso8601()

    change = &(conn |> patch(~p"/api/v1/habits/#{id}", &1) |> data())
    assert change.(habit) == habit
    assert %{"on_weekday" => 2, "on_day" => nil} = change.(%{schedule: "weekly", on_weekday: 2})

    yesterday = today |> Date.add(-1) |> Date.to_iso8601()
    interval = %{type: "interval", interval_count: 3, interval_unit: "day"}

    assert %{
             "type" => "interval",
             "last_done_on" => ^yesterday,
             "schedule" => nil,
             "days_left" => 2
           } =
             change.(Map.put(interval, :last_done_on, yesterday))
  end
end
