defmodule Liripip.RateLimitTest do
  use ExUnit.Case, async: true

  alias Liripip.RateLimit

  @limit {3, :timer.minutes(5)}

  setup do
    %{key: make_ref()}
  end

  test "refuses attempts over the limit, for that key only", %{key: key} do
    for _ <- 1..3, do: assert(RateLimit.attempt(key, @limit) == :ok)
    assert {:error, {:rate_limited, seconds}} = RateLimit.attempt(key, @limit)
    assert seconds in 295..300
    assert RateLimit.attempt(make_ref(), @limit) == :ok
  end

  test "allows attempts again after the wait, however often it was refused", %{key: key} do
    limit = {1, 50}
    assert RateLimit.attempt(key, limit) == :ok
    for _ <- 1..5, do: assert({:error, _} = RateLimit.attempt(key, limit))

    # The time is up to Hammer, so this has to really wait
    Process.sleep(60)
    assert RateLimit.attempt(key, limit) == :ok
  end

  test "simultaneous attempts can't exceed the limit", %{key: key} do
    results =
      1..50
      |> Task.async_stream(fn _ -> RateLimit.attempt(key, @limit) end, max_concurrency: 50)
      |> Enum.map(fn {:ok, result} -> result end)

    assert Enum.count(results, &(&1 == :ok)) == 3
  end

  test "can be reset", %{key: key} do
    for _ <- 1..4, do: RateLimit.attempt(key, @limit)
    assert RateLimit.reset(key, @limit) == :ok
    for _ <- 1..3, do: assert(RateLimit.attempt(key, @limit) == :ok)
    assert {:error, _} = RateLimit.attempt(key, @limit)
  end
end
