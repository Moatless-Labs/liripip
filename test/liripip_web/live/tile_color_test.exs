defmodule LiripipWeb.HabitLive.TileColorTest do
  use ExUnit.Case, async: true

  alias LiripipWeb.HabitLive.TileColor

  doctest TileColor

  defp parts(progress) do
    ~r/[\d.]+/
    |> Regex.scan(TileColor.css(progress))
    |> Enum.map(fn [n] -> n |> Float.parse() |> elem(0) end)
  end

  test "is clearly red when due and near-black red at 150%" do
    assert [0.49, 0.185, 27.0] = parts(1.0)
    assert [0.17, 0.06, 20.0] = parts(1.5)
  end

  test "stays put outside the scale" do
    assert TileColor.css(40.0) == TileColor.css(1.5)
    assert TileColor.css(-1.0) == TileColor.css(0.0)
    assert TileColor.percent(40.0) == 100
  end

  test "always moves away from green, then only gets darker" do
    hues = for step <- 0..15, do: step |> Kernel./(10) |> parts() |> List.last()
    assert hues == Enum.sort(hues, :desc)

    lightness = for step <- 10..15, do: step |> Kernel./(10) |> parts() |> hd()
    assert lightness == Enum.sort(lightness, :desc)
  end
end
