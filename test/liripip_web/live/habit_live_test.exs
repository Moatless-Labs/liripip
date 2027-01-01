defmodule LiripipWeb.HabitLiveTest do
  use LiripipWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Liripip.AccountsFixtures
  import Liripip.HabitsFixtures

  alias Liripip.Habits

  setup :register_and_log_in_user

  defp names(lv) do
    lv
    |> render()
    |> LazyHTML.from_document()
    |> LazyHTML.query(".tile-name")
    |> Enum.map(&LazyHTML.text/1)
  end

  test "asks visitors to log in, without calling it an error" do
    conn = get(build_conn(), ~p"/")
    assert redirected_to(conn) == ~p"/users/log-in"
    refute Phoenix.Flash.get(conn.assigns.flash, :error)
  end

  describe "the grid" do
    test "explains itself when empty", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/")
      assert has_element?(lv, "#no-habits")
    end

    test "shows the most urgent first, with the time in words", %{conn: conn, scope: scope} do
      habit_fixture(scope, name: "Fresh")
      habit_fixture(scope, name: "Late", days_ago: 11)
      habit_fixture(scope, name: "Due", days_ago: 10)
      habit_fixture(user_scope_fixture(), name: "Not mine")

      {:ok, lv, _html} = live(conn, ~p"/")
      assert names(lv) == ~w(Late Due Fresh)
      assert has_element?(lv, ".tile", "1 day overdue")
      assert has_element?(lv, ".tile", "Due today")
      assert has_element?(lv, ".tile", "10 days left")
    end

    test "picks up changes made elsewhere", %{conn: conn, scope: scope} do
      {:ok, lv, _html} = live(conn, ~p"/")
      habit_fixture(scope, name: "From another tab")
      assert names(lv) == ["From another tab"]
    end

    test "can be sorted, which is remembered and reaches other tabs", context do
      %{conn: conn, scope: scope} = context
      habit_fixture(scope, name: "banana", days_ago: 8)
      {:ok, lv, _html} = live(conn, ~p"/")
      # There is nothing to sort yet
      refute has_element?(lv, "#sort-form")
      habit_fixture(scope, name: "Apple", days_ago: 4)
      {:ok, other_tab, _html} = live(conn, ~p"/")
      assert names(lv) == ~w(banana Apple)

      lv |> form("#sort-form", sort: "name") |> render_change()
      {:ok, next_visit, _html} = live(conn, ~p"/")

      for page <- [lv, other_tab, next_visit] do
        assert names(page) == ~w(Apple banana)
        assert has_element?(page, "#sort-form option[value=name][selected]")
      end
    end

    test "a habit that is done moves to its place in the chosen order", context do
      %{conn: conn, scope: scope} = context
      banana = habit_fixture(scope, name: "banana", days_ago: 8)
      habit_fixture(scope, name: "Apple", days_ago: 4)
      {:ok, _} = Habits.put_sort(scope, "last_done")
      {:ok, lv, _html} = live(conn, ~p"/")
      assert names(lv) == ~w(banana Apple)
      render_click(lv, "complete", %{"id" => banana.id})
      assert names(lv) == ~w(Apple banana)
    end

    test "an unknown order falls back to urgency", %{conn: conn, scope: scope} do
      habit_fixture(scope, name: "Fresh")
      habit_fixture(scope, name: "Late", days_ago: 11)
      {:ok, _} = Habits.put_sort(scope, "name")
      {:ok, lv, _html} = live(conn, ~p"/")

      for params <- [%{"sort" => "bogus"}, %{}] do
        render_change(lv, "sort", params)
        assert names(lv) == ~w(Late Fresh)
        assert has_element?(lv, "#sort-form option[value=urgency][selected]")
      end
    end

    test "moves on when the day changes", %{conn: conn, scope: scope} do
      habit_fixture(scope)
      {:ok, lv, _html} = live(conn, ~p"/")

      # Pretend the page was loaded yesterday
      :sys.replace_state(lv.pid, fn state ->
        update_in(state.socket, fn socket ->
          Phoenix.Component.assign(socket, today: Date.add(socket.assigns.today, -1), habits: [])
        end)
      end)

      send(lv.pid, :check_day)
      assert names(lv) == ["Water the plants"]
    end
  end

  describe "adding a habit" do
    test "asks for a name, an interval and the last time", %{conn: conn, scope: scope} do
      today = Habits.today(scope)
      {:ok, lv, _html} = live(conn, ~p"/")
      lv |> element("#new-habit") |> render_click()
      assert_patch(lv, ~p"/habits/new")

      # Done today unless told otherwise
      assert has_element?(lv, "#habit_last_completed_on[value='#{today}']")

      lv
      |> form("#habit-form",
        habit: %{
          name: "Call mom",
          interval_count: 2,
          interval_unit: "week",
          last_completed_on: Date.add(today, -4)
        }
      )
      |> render_submit()

      assert_patch(lv, ~p"/")
      assert has_element?(lv, ".tile", "Call mom")
      assert has_element?(lv, ".tile", "10 days left")
    end

    test "explains mistakes while typing and when saving", %{conn: conn, scope: scope} do
      {:ok, lv, _html} = live(conn, ~p"/habits/new")
      future = Date.add(Habits.today(scope), 1)

      assert lv
             |> form("#habit-form", habit: %{name: "Call mom", last_completed_on: future})
             |> render_change() =~ "in the future"

      assert lv |> form("#habit-form", habit: %{name: ""}) |> render_submit() =~ "be blank"

      long = String.duplicate("a", 2001)
      lv |> form("#habit-form", habit: %{description: long}) |> render_submit()
      assert has_element?(lv, "#habit-form", "should be at most 2000 character(s)")
      assert has_element?(lv, "#habit_description", long)
    end
  end

  describe "details" do
    setup %{scope: scope} do
      %{habit: habit_fixture(scope, name: "Call mom", days_ago: 3)}
    end

    test "say how often, when last, and when due", %{conn: conn, habit: habit} do
      {:ok, lv, _html} = live(conn, ~p"/")
      details = "#details-#{habit.id}"
      assert has_element?(lv, details, "Every 10 days")
      assert has_element?(lv, details, "(3 days ago)")
      assert has_element?(lv, details, "(7 days left)")
    end

    test "show the description, if there is one", %{conn: conn, habit: habit} do
      {:ok, lv, _html} = live(conn, ~p"/habits/#{habit}/edit")
      refute has_element?(lv, ".habit-description")

      html = "<b>Ask</b> for Sam.\nNot Kim."
      lv |> form("#habit-form", habit: %{description: html}) |> render_submit()
      # As text, so the tags aren't elements
      assert has_element?(lv, "#details-#{habit.id} .habit-description", "<b>Ask</b> for Sam.")
      refute has_element?(lv, ".habit-description b")

      {:ok, lv, _html} = live(conn, ~p"/habits/#{habit}/edit")
      assert has_element?(lv, "#habit_description", "Not Kim.")
      lv |> form("#habit-form", habit: %{description: ""}) |> render_submit()
      refute has_element?(lv, ".habit-description")
    end

    test "link addresses in the description", %{conn: conn, scope: scope} do
      text = "Book:\nhttps://salon.example.com/book?a=1&b=2. Not javascript:alert(1)"
      habit = habit_fixture(scope, description: text)
      {:ok, lv, _html} = live(conn, ~p"/")
      description = "#details-#{habit.id} .habit-description"
      # The mouse can click it in a preview, but the keyboard can't get there
      assert has_element?(lv, "#{description} a[href][tabindex='-1']")
      lv |> element("#tile-#{habit.id}") |> render_click()
      refute has_element?(lv, "#{description} a[tabindex]")

      link = "a[href='https://salon.example.com/book?a=1&b=2'][target='_blank']"
      assert has_element?(lv, "#{description} #{link}[rel='noopener noreferrer']")

      # Exactly as written, without spaces or lines from the template
      html = lv |> element(description) |> render() |> LazyHTML.from_fragment()
      assert LazyHTML.text(html) == text
      assert html |> LazyHTML.query("a") |> Enum.count() == 1
    end

    test "are pinned one at a time", %{conn: conn, scope: scope, habit: habit} do
      other = habit_fixture(scope)
      {:ok, lv, _html} = live(conn, ~p"/")

      lv |> element("#tile-#{habit.id}") |> render_click()
      assert has_element?(lv, "#habit-#{habit.id}.is-pinned")

      lv |> element("#tile-#{other.id}") |> render_click()
      assert has_element?(lv, "#habit-#{other.id}.is-pinned")
      refute has_element?(lv, "#habit-#{habit.id}.is-pinned")

      # A late unpin of the first tile leaves the second alone
      render_click(lv, "unpin", %{"id" => habit.id})
      assert has_element?(lv, "#habit-#{other.id}.is-pinned")

      lv |> element("#details-#{other.id}") |> render_keydown(%{"key" => "Escape"})
      refute has_element?(lv, ".is-pinned")
    end
  end

  describe "marking a habit as done" do
    setup %{conn: conn, scope: scope} do
      habit = habit_fixture(scope, name: "Call mom", days_ago: 12)
      habit_fixture(scope, name: "Haircut", days_ago: 5)
      {:ok, lv, _html} = live(conn, ~p"/")
      %{lv: lv, habit: habit}
    end

    test "with the button resets the tile and closes the details", %{lv: lv, habit: habit} do
      lv |> element("#tile-#{habit.id}") |> render_click()
      lv |> element("#details-#{habit.id} button", "Done today") |> render_click()

      assert names(lv) == ["Haircut", "Call mom"]
      assert has_element?(lv, "#tile-#{habit.id}", "10 days left")
      assert has_element?(lv, "#undo", "Done today: Call mom")
      refute has_element?(lv, ".is-pinned")
    end

    test "with a double click does the same", %{lv: lv, habit: habit} do
      lv |> element("#habit-#{habit.id}") |> render_hook("complete", %{id: habit.id})
      assert has_element?(lv, "#tile-#{habit.id}", "10 days left")
    end

    test "can be undone", %{lv: lv, habit: habit} do
      lv |> element("#habit-#{habit.id}") |> render_hook("complete", %{id: habit.id})
      lv |> element("#undo button") |> render_click()

      assert names(lv) == ["Call mom", "Haircut"]
      assert has_element?(lv, "#tile-#{habit.id}", "2 days overdue")
      refute has_element?(lv, "#undo")
    end

    test "stops offering undo after a while, unless there is a newer one", %{lv: lv, habit: habit} do
      lv |> element("#habit-#{habit.id}") |> render_hook("complete", %{id: habit.id})
      send(lv.pid, {:expire_undo, make_ref()})
      assert has_element?(lv, "#undo")

      %{undo: %{ref: ref}} = :sys.get_state(lv.pid).socket.assigns
      send(lv.pid, {:expire_undo, ref})
      refute has_element?(lv, "#undo")
    end

    test "twice in a day says so", %{lv: lv, habit: habit} do
      lv |> element("#habit-#{habit.id}") |> render_hook("complete", %{id: habit.id})
      html = lv |> element("#habit-#{habit.id}") |> render_hook("complete", %{id: habit.id})
      assert html =~ "Today is already recorded for Call mom."
    end

    test "ignores habits that are not on the page", %{lv: lv} do
      theirs = habit_fixture(user_scope_fixture(), days_ago: 2)
      render_hook(lv, "complete", %{id: theirs.id})
      refute has_element?(lv, "#undo")
    end
  end

  describe "recording another day" do
    setup %{conn: conn, scope: scope} do
      habit = habit_fixture(scope, name: "Call mom", days_ago: 6)
      {:ok, lv, _html} = live(conn, ~p"/")
      lv |> element("#tile-#{habit.id}") |> render_click()
      %{lv: lv, habit: habit, today: Habits.today(scope)}
    end

    defp record(lv, date) do
      lv |> form("#completion-form", completion: %{completed_on: date}) |> render_submit()
    end

    test "counts from that day", %{lv: lv, habit: habit, today: today} do
      record(lv, Date.add(today, -2))
      assert has_element?(lv, "#tile-#{habit.id}", "8 days left")
      refute has_element?(lv, ".is-pinned")

      lv |> element("#undo button") |> render_click()
      assert has_element?(lv, "#tile-#{habit.id}", "4 days left")
    end

    test "explains why an older day changes nothing", %{lv: lv, habit: habit, today: today} do
      record(lv, Date.add(today, -9))
      assert has_element?(lv, "#tile-#{habit.id}", "4 days left")
      assert has_element?(lv, "#undo", "Call mom was last done later")
    end

    test "keeps the details open to explain mistakes", %{lv: lv, today: today} do
      assert record(lv, Date.add(today, 1)) =~ "in the future"
      assert record(lv, Date.add(today, -6)) =~ "is already recorded"
      assert has_element?(lv, ".is-pinned")
    end
  end

  describe "history" do
    setup %{conn: conn, scope: scope} do
      habit = habit_fixture(scope, name: "Call mom", days_ago: 6)
      {:ok, lv, _html} = live(conn, ~p"/")
      lv |> element("#tile-#{habit.id}") |> render_click()
      %{lv: lv, habit: habit, today: Habits.today(scope)}
    end

    defp complete(scope, habit, date) do
      {:ok, completion} = Habits.complete_habit(scope, habit, %{completed_on: date})
      completion
    end

    defp open_history(lv), do: lv |> element("#history-toggle") |> render_click()
    defp remove(lv, id), do: lv |> element("#completion-#{id} button") |> render_click()

    test "opens and closes, and starts closed on the next tile", context do
      %{lv: lv, scope: scope} = context
      other = habit_fixture(scope)
      open_history(lv)
      assert has_element?(lv, "#history li")
      lv |> element("#history-toggle") |> render_click()
      refute has_element?(lv, "#history")

      open_history(lv)
      lv |> element("#tile-#{other.id}") |> render_click()
      refute has_element?(lv, "#history")
    end

    test "removing the latest completion counts from the one before", context do
      %{lv: lv, scope: scope, habit: habit, today: today} = context
      mistake = complete(scope, habit, Date.add(today, -1))
      open_history(lv)
      assert has_element?(lv, "#history li:first-child#completion-#{mistake.id}")

      remove(lv, mistake.id)
      assert has_element?(lv, "#tile-#{habit.id}", "4 days left")
      refute has_element?(lv, "#completion-#{mistake.id}")
      assert has_element?(lv, "#habit-#{habit.id}.is-pinned")

      lv |> element("#undo button") |> render_click()
      assert has_element?(lv, "#tile-#{habit.id}", "9 days left")
    end

    test "removing an older completion leaves the due date alone", context do
      %{lv: lv, scope: scope, habit: habit, today: today} = context
      older = complete(scope, habit, Date.add(today, -8))
      open_history(lv)
      remove(lv, older.id)
      assert has_element?(lv, "#tile-#{habit.id}", "4 days left")
      refute has_element?(lv, "#completion-#{older.id}")
    end

    test "explains why the only completion stays", %{lv: lv} do
      open_history(lv)
      assert has_element?(lv, "#only-completion")
      refute has_element?(lv, "#history li button")
    end

    test "picks up changes made elsewhere", context do
      %{lv: lv, scope: scope, habit: habit, today: today} = context
      open_history(lv)
      completion = complete(scope, habit, today)
      assert has_element?(lv, "#completion-#{completion.id} button")

      {:ok, _} = Habits.delete_completion(scope, completion.id)
      assert has_element?(lv, "#only-completion")

      {:ok, _} = Habits.delete_habit(scope, habit)
      refute has_element?(lv, "#history")
    end

    test "loads long histories in parts", context do
      %{lv: lv, scope: scope, habit: habit, today: today} = context
      for days <- 7..30, do: complete(scope, habit, Date.add(today, -days))
      open_history(lv)
      assert has_element?(lv, "#history li:nth-child(20)")
      refute has_element?(lv, "#history li:nth-child(21)")

      lv |> element("#show-older") |> render_click()
      assert has_element?(lv, "#history li:nth-child(25)")
      refute has_element?(lv, "#show-older")
    end

    test "other people's completions can't be removed", %{lv: lv, today: today} do
      owner = user_scope_fixture()
      theirs = complete(owner, habit_fixture(owner, days_ago: 2), today)
      render_click(lv, "remove_completion", %{"id" => theirs.id})
      assert Liripip.Repo.reload(theirs)
      refute has_element?(lv, "#undo")
    end
  end

  describe "editing and deleting" do
    setup %{conn: conn, scope: scope} do
      habit = habit_fixture(scope, name: "Call mom", days_ago: 6)
      {:ok, lv, _html} = live(conn, ~p"/")
      lv |> element("#tile-#{habit.id}") |> render_click()
      %{lv: lv, habit: habit}
    end

    test "a new interval counts from the same day", %{lv: lv, habit: habit} do
      lv |> element("#details-#{habit.id} a", "Edit") |> render_click()
      assert_patch(lv, ~p"/habits/#{habit}/edit")
      assert has_element?(lv, "#habit_name[value='Call mom']")

      assert lv |> form("#habit-form", habit: %{interval_count: 0}) |> render_change() =~
               "must be greater than 0"

      lv
      |> form("#habit-form", habit: %{name: "Call mum", interval_count: 20})
      |> render_submit()

      assert_patch(lv, ~p"/")
      assert has_element?(lv, "#tile-#{habit.id}", "Call mum")
      assert has_element?(lv, "#tile-#{habit.id}", "14 days left")
    end

    test "deleting asks first and removes the tile", %{lv: lv, habit: habit} do
      delete = element(lv, "#details-#{habit.id} button[data-confirm]", "Delete")
      render_click(delete)
      assert has_element?(lv, "#no-habits")
    end

    test "archiving removes the tile and can be undone", %{lv: lv, habit: habit} do
      lv |> element("#details-#{habit.id} button", "Archive") |> render_click()
      refute has_element?(lv, ".tile")
      assert has_element?(lv, "#undo", "Archived: Call mom")

      # Even if midnight passes in between, this doesn't count as time in the archive
      yesterday = DateTime.add(DateTime.utc_now(:second), -1, :day)
      Liripip.Repo.update_all(Habits.Habit, set: [archived_at: yesterday])
      lv |> element("#undo button") |> render_click()
      assert Liripip.Repo.all(Habits.ArchivePeriod) == []
      assert has_element?(lv, "#tile-#{habit.id}", "4 days left")
      refute has_element?(lv, "#archived-link")
    end

    test "going back to the edit form of an archived habit shows the tiles", context do
      %{lv: lv, habit: habit} = context
      lv |> element("#details-#{habit.id} button", "Archive") |> render_click()
      render_patch(lv, ~p"/habits/#{habit}/edit")
      assert_patch(lv, ~p"/")
      assert render(lv) =~ "This is no longer among your habits."
      refute has_element?(lv, "#habit-form")
      assert has_element?(lv, "#undo", "Archived: Call mom")
    end

    test "a removed day can be put back after the habit was archived", context do
      %{lv: lv, scope: scope, habit: habit} = context
      {:ok, completion} = Habits.complete_habit(scope, habit)
      render_click(lv, "remove_completion", %{"id" => completion.id})
      {:ok, _} = Habits.archive_habit(scope, habit)
      lv |> element("#undo button") |> render_click()
      refute has_element?(lv, "#undo")
      assert {[_, _], false} = Habits.list_completions(scope, habit, 5)
    end

    test "a day can't be removed once the habit is archived", context do
      %{lv: lv, scope: scope, habit: habit} = context
      {:ok, completion} = Habits.complete_habit(scope, habit)
      {:ok, _} = Habits.archive_habit(scope, habit)

      assert render_click(lv, "remove_completion", %{"id" => completion.id}) =~
               "This is no longer among your habits."

      assert Liripip.Repo.reload(completion)
    end

    test "says when undoing fails", %{lv: lv, scope: scope, habit: habit} do
      lv |> element("#details-#{habit.id} button", "Archive") |> render_click()
      {:ok, _} = Habits.delete_habit(scope, habit)

      assert lv |> element("#undo button") |> render_click() =~
               "This can&#39;t be undone anymore."
    end

    test "archiving a habit that is gone says so", %{lv: lv, scope: scope, habit: habit} do
      {:ok, _} = Habits.delete_habit(scope, habit)

      assert render_click(lv, "archive", %{"id" => habit.id}) =~
               "This is no longer among your habits."
    end

    test "a page that is behind can't mark an archived habit as done", context do
      %{lv: lv, scope: scope, habit: habit} = context
      habits = :sys.get_state(lv.pid).socket.assigns.habits
      {:ok, _} = Habits.archive_habit(scope, habit)
      render(lv)

      # As if the update hadn't arrived yet
      :sys.replace_state(lv.pid, fn state ->
        update_in(state.socket, &Phoenix.Component.assign(&1, habits: habits))
      end)

      assert render_click(lv, "complete", %{"id" => habit.id}) =~
               "This is no longer among your habits."

      refute has_element?(lv, "#undo")
    end

    test "other people's habits can't be reached", %{conn: conn, lv: lv} do
      theirs = habit_fixture(user_scope_fixture())

      {:ok, lv2, html} = conn |> live(~p"/habits/#{theirs}/edit") |> follow_redirect(conn, ~p"/")
      assert html =~ "This is no longer among your habits."
      refute has_element?(lv2, "#habit-form")

      render_click(lv, "delete", %{"id" => theirs.id})
      assert Liripip.Repo.reload(theirs)
    end
  end
end
