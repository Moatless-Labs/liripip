defmodule LiripipWeb.API.CompletionControllerTest do
  use LiripipWeb.ConnCase, async: true

  import Liripip.AccountsFixtures
  import Liripip.HabitsFixtures

  alias Liripip.Habits

  setup :register_and_log_in_device

  setup %{scope: scope} do
    today = Habits.today(scope)
    %{habit: habit_fixture(scope, days_ago: 5), today: today, last: Date.add(today, -5)}
  end

  defp body(conn, status), do: json_response(conn, status)

  defp dates(scope, habit) do
    {completions, false} = Habits.list_completions(scope, habit, 100)
    Enum.map(completions, & &1.completed_on)
  end

  test "need a token", %{habit: habit, last: last} do
    assert build_conn() |> post(~p"/api/v1/habits/#{habit}/completions") |> body(401)

    assert build_conn()
           |> delete(~p"/api/v1/habits/#{habit}/completions/#{to_string(last)}")
           |> body(401)
  end

  test "are for today, or an earlier day", %{conn: conn, scope: scope, habit: habit} = context do
    path = ~p"/api/v1/habits/#{habit}/completions"
    earlier = Date.add(context.today, -2)
    assert %{"data" => data} = conn |> post(path, %{done_on: earlier}) |> body(201)
    assert %{"days_left" => 8} = data
    assert data["last_done_on"] == Date.to_iso8601(earlier)

    Habits.subscribe(scope)
    assert %{"data" => %{"days_left" => 10}} = conn |> post(path) |> body(201)
    assert_receive :habits_changed
    assert dates(scope, habit) == [context.today, earlier, context.last]
  end

  test "can be sent again", %{conn: conn, scope: scope, habit: habit, today: today, last: last} do
    path = ~p"/api/v1/habits/#{habit}/completions"
    first = conn |> post(path, %{done_on: today}) |> body(201)
    assert conn |> post(path, %{done_on: today}) |> body(200) == first
    assert dates(scope, habit) == [today, last]
  end

  test "need a day that exists and has come", %{conn: conn, habit: habit, today: today} do
    for {date, message} <- [
          {Date.add(today, 1), "can't be in the future"},
          {"2026-02-30", "is invalid"},
          {"-9999-01-01", "is invalid"},
          {5, "is invalid"},
          {nil, "can't be blank"}
        ] do
      conn =
        conn
        |> put_req_header("content-type", "application/json")
        |> post(~p"/api/v1/habits/#{habit}/completions", Jason.encode!(%{done_on: date}))

      assert body(conn, 422) == %{"errors" => %{"done_on" => [message]}}
    end
  end

  test "can be undone, also repeatedly", %{conn: conn, scope: scope, habit: habit} = context do
    {:ok, _} = Habits.complete_habit(scope, habit)
    path = ~p"/api/v1/habits/#{habit}/completions/#{to_string(context.today)}"

    for _ <- 1..2,
        do: assert(%{"data" => %{"days_left" => 5}} = conn |> delete(path) |> body(200))

    only = delete(conn, ~p"/api/v1/habits/#{habit}/completions/#{to_string(context.last)}")
    assert body(only, 409)["errors"]["detail"] =~ "The only completion"
    assert dates(scope, habit) == [context.last]

    for date <- ["today", "2026-02-30", "-9999-01-01"],
        do: assert(conn |> delete(~p"/api/v1/habits/#{habit}/completions/#{date}") |> body(404))
  end

  test "of archived habits can't be changed",
       %{conn: conn, scope: scope, habit: habit} = context do
    {:ok, _} = Habits.complete_habit(scope, habit)
    {:ok, _} = Habits.archive_habit(scope, habit)
    assert conn |> post(~p"/api/v1/habits/#{habit}/completions") |> body(409)

    assert conn
           |> delete(~p"/api/v1/habits/#{habit}/completions/#{to_string(context.today)}")
           |> body(409)

    assert length(dates(scope, habit)) == 2
  end

  test "of other people can't be changed", %{conn: conn, today: today} do
    other = user_scope_fixture()
    habit = habit_fixture(other, days_ago: 5)
    {:ok, _} = Habits.complete_habit(other, habit)
    assert conn |> post(~p"/api/v1/habits/#{habit}/completions") |> body(404)

    assert conn
           |> delete(~p"/api/v1/habits/#{habit}/completions/#{to_string(today)}")
           |> body(404)

    assert length(dates(other, habit)) == 2
  end
end
