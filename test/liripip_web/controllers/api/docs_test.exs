defmodule LiripipWeb.API.DocsTest do
  use ExUnit.Case, async: true

  test "docs/api.md names the version of the icons" do
    [_, version] = Regex.run(~r/Lucide (\d+\.\d+\.\d+)/, File.read!("docs/api.md"))

    assert File.read!("mix.exs") =~ ~s(tag: "#{version}")
  end

  test "docs/api.md lists every endpoint" do
    routes =
      for %{path: "/api/v1" <> _ = path, verb: verb} <- LiripipWeb.Router.__routes__(),
          # PUT is documented along with PATCH, and * is for unknown addresses
          verb != :*,
          {verb, path} != {:put, "/api/v1/habits/:id"},
          do: "#{verb |> to_string() |> String.upcase()} #{path}"

    documented =
      ~r/^\| \[`([A-Z]+ [^`]+)`\]/m
      |> Regex.scan(File.read!("docs/api.md"), capture: :all_but_first)
      |> List.flatten()

    assert Enum.sort(documented) == Enum.sort(routes)
  end
end
