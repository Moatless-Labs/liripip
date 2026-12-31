defmodule Liripip.Habits.SimultaneousMovesTest do
  # Two connections only see each other's changes when those are really saved,
  # so this doesn't use the sandbox and cleans up after itself
  use ExUnit.Case, async: false

  import Ecto.Query
  import Liripip.AccountsFixtures
  import Liripip.HabitsFixtures

  alias Ecto.Adapters.SQL.Sandbox
  alias Liripip.{Habits, Repo}

  test "a move that waits for another one continues from its result" do
    Sandbox.unboxed_run(Repo, fn ->
      scope = user_scope_fixture()

      try do
        [a, _b, c] = for name <- ~w(A B C), do: group_fixture(scope, name)
        first = move_without_saving(scope, c)
        second = Task.async(fn -> unboxed(fn -> Habits.move_group(scope, a, :down) end) end)
        wait_for_lock()

        send(first.pid, :save)
        assert Task.await(first) == {:ok, 2}
        assert Task.await(second) == {:ok, 2}
        assert Enum.map(Habits.list_groups(scope), & &1.name) == ~w(C A B)
      after
        Repo.delete_all(from u in Liripip.Accounts.User, where: u.id == ^scope.user.id)
      end
    end)
  end

  defp unboxed(fun), do: Sandbox.unboxed_run(Repo, fun)

  # Moves the group up, but keeps the transaction open until told to save
  defp move_without_saving(scope, group) do
    test = self()

    task =
      Task.async(fn ->
        unboxed(fn ->
          Repo.transact(fn ->
            result = Habits.move_group(scope, group, :up)
            send(test, :moved)
            receive do: (:save -> result)
          end)
        end)
      end)

    assert_receive :moved, 2_000
    task
  end

  # Nothing tells us when a connection starts to wait, so this has to look
  defp wait_for_lock(attempts \\ 100) do
    query = """
    SELECT count(*) FROM pg_stat_activity
    WHERE datname = current_database() AND wait_event_type = 'Lock'
    """

    %{rows: [[waiting]]} = Repo.query!(query)

    if waiting == 0 do
      assert attempts > 0, "the second move never waited for the first"
      receive do: (:never -> :ok), after: (20 -> wait_for_lock(attempts - 1))
    end
  end
end
