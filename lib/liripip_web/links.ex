defmodule LiripipWeb.Links do
  @moduledoc """
  Finds web addresses in text that people wrote.
  """

  # What follows an address more often than it belongs to it
  @punctuation ~w(. , ; : ! ? ' * … ’ ” » “)
  @brackets %{")" => "(", "]" => "[", "}" => "{"}

  @doc """
  Splits text into parts that are links and parts that aren't. Together they
  are the whole text again.

      iex> LiripipWeb.Links.split("Book at https://example.com/a.")
      [text: "Book at ", link: "https://example.com/a", text: "."]
  """
  def split(text) do
    # Only these schemes. Others, such as `javascript:`, could run code.
    ~r|(?<![\p{L}\p{N}])https?://[\p{L}\p{N}\[][^\s<>"]*|iu
    |> Regex.split(text, include_captures: true)
    |> Enum.with_index()
    |> Enum.flat_map(fn {part, index} ->
      # Every second part is a match
      if rem(index, 2) == 1, do: split_end(part), else: [text: part]
    end)
    |> Enum.reject(&(&1 == {:text, ""}))
  end

  defp split_end(match) do
    characters = String.graphemes(match)
    address = characters |> Enum.reverse() |> drop_end(Enum.frequencies(characters))
    {address, rest} = Enum.split(characters, length(address))
    [link: Enum.join(address), text: Enum.join(rest)]
  end

  defp drop_end([last | start] = reversed, counts) do
    if last in @punctuation or unopened?(last, counts),
      do: drop_end(start, Map.update!(counts, last, &(&1 - 1))),
      else: reversed
  end

  # As in "(see https://example.com)", but not "https://example.com/Oven_(disambiguation)"
  defp unopened?(character, counts) do
    case @brackets do
      %{^character => opening} -> counts[character] > Map.get(counts, opening, 0)
      _ -> false
    end
  end
end
