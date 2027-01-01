defmodule Liripip.Habits.Icon do
  @moduledoc """
  The icons that habits can have, from [Lucide](https://lucide.dev).

  They are read when this is compiled, so that a release needs no icon files.
  """

  # Updating the dependency changes this file
  @external_resource "mix.lock"

  @folder Path.expand("../../../deps/lucide/icons", __DIR__)
  @groups Path.expand("../../../deps/lucide/groups", __DIR__)

  # Shown first, because the alphabet starts with arrows and alarms
  @suggested ~w(
    phone message-circle mail users heart gift cake calendar
    sprout flower droplets tree-deciduous shovel dog cat paw-print
    house bed sofa lamp cooking-pot refrigerator washing-machine shirt
    brush-cleaning mop trash recycle wrench hammer paint-roller lightbulb fan
    car person-cycling fuel plane dumbbell footprints person-swimming mountain
    pill stethoscope syringe glasses scissors toothbrush shower-head person-running
    book-open pen headphones guitar camera palette gamepad-2 graduation-cap
    laptop smartphone hard-drive shield-check wallet credit-card receipt landmark
  )

  files =
    for file <- Path.wildcard(Path.join(@folder, "*.json")) do
      name = Path.basename(file, ".json")
      # Only what is inside the <svg> element. The rest is the same for all.
      [_, shapes] =
        Regex.run(~r|<svg[^>]*>(.*)</svg>|s, File.read!(Path.join(@folder, name <> ".svg")))

      {name, shapes |> String.replace(~r/\s+/, " ") |> String.trim(),
       Jason.decode!(File.read!(file))}
    end

  @shapes Map.new(files, fn {name, shapes, _info} -> {name, shapes} end)

  # What icons were called in earlier versions
  @renamed for {name, _shapes, info} <- files,
               %{"name" => old} <- info["aliases"] || [],
               not is_map_key(@shapes, old),
               into: %{},
               do: {old, name}

  # Words for habits that Lucide doesn't have
  @more_words %{
    "brush-cleaning" => ~w(chores),
    "car" => ~w(tires),
    "credit-card" => ~w(bills),
    "droplets" => ~w(filter),
    "house" => ~w(rent),
    "receipt" => ~w(bills rent taxes),
    "scissors" => ~w(hair haircut barber),
    "stethoscope" => ~w(checkup),
    "toothbrush" => ~w(teeth)
  }

  infos = Map.new(files, fn {name, _shapes, info} -> {name, info} end)

  groups =
    for file <- Path.wildcard(Path.join(@groups, "*.json")),
        into: %{},
        do: {Path.basename(file, ".json"), Jason.decode!(File.read!(file))["tags"]}

  # Many keywords are references to those of a group or another icon. Fails for
  # an unknown one, since the search would be worse without anyone noticing.
  keywords = fn keywords, tags ->
    Enum.flat_map(tags, fn
      "$group:" <> group -> Map.fetch!(groups, group)
      "$extends:" <> name -> keywords.(keywords, Map.fetch!(infos, name)["tags"])
      <<"$", letter, _::binary>> = tag when letter in ?a..?z -> raise "unknown reference #{tag}"
      tag -> [tag]
    end)
  end

  words = &(&1 |> String.downcase() |> String.split(~r/[^\p{L}\p{N}]+/u, trim: true))

  # Name, the words in the name, and the words it can also be found by
  @index for {name, _shapes, info} <- files,
             !info["deprecated"],
             do:
               {name, words.(name),
                Enum.uniq(
                  Enum.flat_map(keywords.(keywords, info["tags"]), words) ++
                    Map.get(@more_words, name, [])
                )}

  @names @suggested ++ (Enum.map(@index, &elem(&1, 0)) -- @suggested)

  @doc """
  The name an icon has now, which differs if it was renamed. Returns `nil` if
  there is no such icon.

      iex> Liripip.Habits.Icon.current_name("phone")
      "phone"
      iex> Liripip.Habits.Icon.current_name("help-circle")
      "circle-question-mark"
      iex> Liripip.Habits.Icon.current_name("nope")
      nil
  """
  def current_name(name) when is_map_key(@shapes, name), do: name
  def current_name(name), do: @renamed[name]

  @doc """
  Like `current_name/1`, but leaves the name as it is if there is no such icon,
  which can happen to a habit when a later version drops it.
  """
  def newest_name(name), do: current_name(name) || name

  @doc """
  The SVG elements of an icon, for a canvas of 24 by 24. Returns `nil` if there
  is no such icon, which can happen to a habit when a later version drops it.
  """
  def shapes(name), do: @shapes[current_name(name)]

  @doc """
  The names of icons that match all words, the best matches first. Without any
  words these are all icons, starting with some that suit habits.

      iex> Liripip.Habits.Icon.search("call") |> Enum.take(3)
      ["phone-call", "phone", "headset"]
  """
  def search(text) do
    case text |> String.slice(0, 50) |> words() do
      [] ->
        @names

      wanted ->
        for(
          {name, in_name, tags} <- @index,
          score = score(wanted, in_name, tags),
          do: {score, name not in @suggested, length(in_name), name}
        )
        |> Enum.sort()
        |> Enum.map(&elem(&1, 3))
    end
  end

  defp words(text),
    do: text |> String.downcase() |> String.split(~r/[^\p{L}\p{N}]+/u, trim: true)

  # Lower is better. The word that matches worst decides.
  defp score(wanted, in_name, tags) do
    scores = Enum.map(wanted, &score_word(&1, in_name, tags))
    if Enum.all?(scores), do: Enum.max(scores)
  end

  defp score_word(word, in_name, tags) do
    cond do
      word in in_name -> 0
      word in tags -> 1
      Enum.any?(in_name, &String.starts_with?(&1, word)) -> 2
      Enum.any?(tags, &String.starts_with?(&1, word)) -> 3
      true -> nil
    end
  end
end
