defmodule Liripip.CIFailureCheckTest do
  use ExUnit.Case, async: true

  test "fails on purpose" do
    assert 1 + 1 == 3
  end
end
