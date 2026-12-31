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
    [lightness, chroma, hue] = oklch(progress)
    "oklch(#{lightness} #{chroma} #{hue})"
  end

  @doc """
  Returns the same color for apps, which don't know OKLCH.

      iex> LiripipWeb.HabitLive.TileColor.hex(0.0)
      "#217541"
  """
  def hex(progress) do
    [lightness, chroma, hue] = oklch(progress)
    radians = hue * :math.pi() / 180
    a = chroma * :math.cos(radians)
    b = chroma * :math.sin(radians)

    # From the definition of Oklab: https://bottosson.github.io/posts/oklab/
    l = (lightness + 0.3963377774 * a + 0.2158037573 * b) ** 3
    m = (lightness - 0.1055613458 * a - 0.0638541728 * b) ** 3
    s = (lightness - 0.0894841775 * a - 1.2914855480 * b) ** 3

    red = 4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s
    green = -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s
    blue = -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s
    "#" <> Base.encode16(<<to_byte(red), to_byte(green), to_byte(blue)>>)
  end

  defp to_byte(linear) do
    encoded =
      if linear <= 0.0031308,
        do: 12.92 * linear,
        else: 1.055 * linear ** (1 / 2.4) - 0.055

    encoded |> max(0.0) |> min(1.0) |> Kernel.*(255) |> round()
  end

  defp oklch(progress) do
    progress = progress |> max(0.0) |> min(@max_progress)

    @stops
    |> Enum.zip(tl(@stops))
    |> Enum.find(fn {_from, to} -> progress <= elem(to, 0) end)
    |> interpolate(progress)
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
