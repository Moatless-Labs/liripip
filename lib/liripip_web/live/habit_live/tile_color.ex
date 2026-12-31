defmodule LiripipWeb.HabitLive.TileColor do
  @moduledoc """
  Turns the progress of a habit into the color of its tile.

  Green when just done, through ochre, to a clear red on the due date, and on
  to a near-black red at one and a half intervals, where it stops.
  """

  # {progress, lightness, chroma, hue} in OKLCH, where even steps look even.
  # Lightness stays low enough for white text to be readable on every step
  # (a contrast of at least 4.5:1), so check that before making any lighter.
  @stops [
    {0.0, 0.50, 0.115, 152},
    {0.5, 0.53, 0.105, 105},
    {0.8, 0.54, 0.13, 58},
    {1.0, 0.49, 0.185, 27},
    {1.5, 0.17, 0.06, 20}
  ]
  @max_progress 1.5

  @doc """
  Returns a CSS color.

      iex> LiripipWeb.HabitLive.TileColor.css(0.0)
      "oklch(0.5 0.115 152.0)"
  """
  def css(progress) do
    progress = progress |> max(0.0) |> min(@max_progress)

    [lightness, chroma, hue] =
      @stops
      |> Enum.zip(tl(@stops))
      |> Enum.find(fn {_from, to} -> progress <= elem(to, 0) end)
      |> interpolate(progress)

    "oklch(#{lightness} #{chroma} #{hue})"
  end

  @doc """
  Returns how much of the scale has been used, as a percentage.
  """
  def percent(progress), do: round(min(progress / @max_progress, 1.0) * 100)

  defp interpolate({from, to}, progress) do
    [start | from] = Tuple.to_list(from)
    [stop | to] = Tuple.to_list(to)
    share = (progress - start) / (stop - start)
    Enum.zip_with(from, to, fn a, b -> Float.round(a + (b - a) * share, 3) end)
  end
end
