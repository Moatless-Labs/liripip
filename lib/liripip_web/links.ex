defmodule LiripipWeb.Links do
  @moduledoc """
  Finds web addresses in text that people wrote.
  """

  # What follows an address more often than it belongs to it
  @punctuation ~w(. , ; : ! ? ' * ` … ’ ” » “)
  @brackets %{")" => "(", "]" => "[", "}" => "{"}
  @opening Map.values(@brackets)

  @doc """
  Splits text into parts that are links and parts that aren't. Together they
  are the whole text again.

      iex> LiripipWeb.Links.split("Book at https://example.com/a.")
      [text: "Book at ", link: "https://example.com/a", text: "."]
  """
  def split(""), do: []

  def split(text) do
    # Only these schemes. Others, such as `javascript:`, could run code. Chinese
    # and Japanese punctuation ends an address, because no space follows it.
    address = ~r|(?<![\p{L}\p{N}])https?://[\p{L}\p{N}\[][^\s<>"、。〈-】〔-〛！（），．：；？［］｛｝｟-､]*|iu

    case Regex.split(address, text, include_captures: true, parts: 2) do
      [text] ->
        [text: text]

      [before, match, rest] ->
        link = match |> String.graphemes() |> until_unopened(%{}, []) |> drop_punctuation()
        rest = binary_part(match, byte_size(link), byte_size(match) - byte_size(link)) <> rest
        Enum.reject([text: before, link: link], &(&1 == {:text, ""})) ++ split(rest)
    end
  end

  # As in "(see https://example.com)", but not "https://example.com/Oven_(baking)".
  # Returns the characters in reverse.
  defp until_unopened([character | rest], open, seen) do
    case @brackets do
      %{^character => opening} ->
        if Map.get(open, opening, 0) > 0,
          do: until_unopened(rest, Map.update!(open, opening, &(&1 - 1)), [character | seen]),
          else: seen

      _ when character in @opening ->
        until_unopened(rest, Map.update(open, character, 1, &(&1 + 1)), [character | seen])

      _ ->
        until_unopened(rest, open, [character | seen])
    end
  end

  defp until_unopened([], _open, seen), do: seen

  defp drop_punctuation([last | start]) when last in @punctuation, do: drop_punctuation(start)
  defp drop_punctuation(reversed), do: reversed |> Enum.reverse() |> Enum.join()
end
