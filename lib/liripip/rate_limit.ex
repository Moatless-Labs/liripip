defmodule Liripip.RateLimit do
  @moduledoc """
  Refuses repeated attempts at something once there are too many.

  Attempts count from the first one until its window ends. Refused attempts
  don't make the wait longer.

  Counts are kept in memory. They are lost on restart and not shared between
  nodes; Hammer's Redis backend could do that.
  """
  use Hammer, backend: :ets, algorithm: :fix_window_per_key

  @type limit :: {attempts :: pos_integer, window_ms :: pos_integer}

  @doc """
  Counts an attempt, and refuses it if it is over the limit.

  Call this before doing the work that is being limited. Counting afterwards
  would let any number of simultaneous attempts through.
  """
  @spec attempt(term, limit) :: :ok | {:error, {:rate_limited, seconds :: pos_integer}}
  def attempt(key, {attempts, window_ms}) do
    case hit(key, window_ms, attempts) do
      {:allow, _count} -> :ok
      {:deny, wait_ms} -> {:error, {:rate_limited, ceil(wait_ms / 1000)}}
    end
  end

  @doc """
  Forgets earlier attempts.
  """
  @spec reset(term, limit) :: :ok
  def reset(key, {_attempts, window_ms}) do
    # Administrator commands run without the rest of the app, so without counts
    if :ets.whereis(__MODULE__) != :undefined, do: set(key, window_ms, 0)
    :ok
  end
end
