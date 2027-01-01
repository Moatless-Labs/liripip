defmodule Liripip.Habits.IconTest do
  use ExUnit.Case, async: true

  alias Liripip.Habits.Icon

  doctest Icon

  test "every icon can be found once, and drawn" do
    names = Icon.search("")
    assert length(names) > 2000
    assert names == Enum.uniq(names)

    for name <- names do
      # Also finds suggestions that don't exist
      assert Icon.shapes(name) =~ ~r/^(<(path|circle|rect|line|ellipse|polyline) [^<>]*\/> ?)+$/
      assert name in Icon.search(name)
    end
  end

  test "searches names and keywords for all words" do
    assert hd(Icon.search("car")) == "car"
    assert hd(Icon.search(" DOG ")) == "dog"
    assert "sprout" in Icon.search("plant")
    assert "toothbrush" in Icon.search("dentist")
    assert "glass-water" in Icon.search("water gl")
    assert Icon.search("phone xyz") == []
    assert hd(Icon.search("haircut")) == "scissors"
    for odd <- ["-", "  ", "\\ (.* ["], do: assert(Icon.search(odd) == Icon.search(""))
  end

  test "finds icons by the keywords they share" do
    for {word, name} <- [
          {"password", "lock"},
          {"profile", "user"},
          {"money", "euro"},
          {"appointment", "clipboard-clock"}
        ],
        do: assert(name in Icon.search(word))

    # Not by how the sharing is written down
    for word <- ["extends", "group:lock"], do: assert(Icon.search(word) == [])
    assert length(Icon.search("group")) < 100
  end

  test "renamed icons can still be drawn" do
    assert Icon.shapes("help-circle") == Icon.shapes("circle-question-mark")
    refute "help-circle" in Icon.search("help")
    assert Icon.shapes("nope") == nil
  end
end
