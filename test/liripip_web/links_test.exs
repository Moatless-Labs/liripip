defmodule LiripipWeb.LinksTest do
  use ExUnit.Case, async: true

  alias LiripipWeb.Links

  doctest Links

  defp links(text), do: for({:link, link} <- Links.split(text), do: link)

  test "finds addresses anywhere in the text" do
    text =
      "https://a.example\nthen HTTP://b.example:8080/x?y=1&z=2#top or https://blåbær.example/é"

    assert links(text) ==
             ~w(https://a.example HTTP://b.example:8080/x?y=1&z=2#top https://blåbær.example/é)
  end

  test "leaves out what follows an address" do
    for {text, link} <- [
          {"https://a.example/x.", "https://a.example/x"},
          {"https://a.example/x?!...", "https://a.example/x"},
          {"(see https://a.example/x).", "https://a.example/x"},
          {"<https://a.example/x>", "https://a.example/x"},
          {~s("https://a.example/x"), "https://a.example/x"},
          {"[x](https://a.example/x)", "https://a.example/x"},
          {"https://a.example/Oven_(baking)", "https://a.example/Oven_(baking)"},
          {"(https://a.example/Oven_(baking))", "https://a.example/Oven_(baking)"},
          {"[https://a.example/x]: a", "https://a.example/x"},
          {"see `https://a.example/x` ok", "https://a.example/x"},
          {"https://a.example/x。次", "https://a.example/x"},
          {"（https://a.example/x）", "https://a.example/x"},
          {"「https://a.example/x」、次", "https://a.example/x"},
          {"https://a.example/東京_(曖昧)！", "https://a.example/東京_(曖昧)"},
          {"https://a.example/한국어", "https://a.example/한국어"},
          {"https://a.example/x/", "https://a.example/x/"},
          {"http://[::1]:4000/", "http://[::1]:4000/"}
        ] do
      assert links(text) == [link]
    end
  end

  test "finds both addresses of a Markdown link" do
    assert links("[https://a.example/x](https://a.example/y).") ==
             ~w(https://a.example/x https://a.example/y)
  end

  test "nothing else is a link" do
    for text <- [
          "",
          "javascript:alert(1)",
          "javascript://a.example/%0aalert(1)",
          "data:text/html,x",
          "ftp://a.example",
          "//a.example",
          "www.a.example",
          "me@a.example",
          "https://",
          "https:// a.example",
          "https://...",
          "xhttps://a.example"
        ],
        do: assert(links(text) == [])
  end

  test "loses nothing of the text" do
    for text <- [
          "",
          " a  https://a.example).\n\n b ",
          "https://a.example",
          "https://a.example https://b.example...",
          "[https://a.example](https://b.example/x`)。"
        ] do
      assert text |> Links.split() |> Enum.map_join(&elem(&1, 1)) == text
    end
  end
end
