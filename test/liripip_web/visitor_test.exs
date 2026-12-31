defmodule LiripipWeb.VisitorTest do
  # Not async: the setting is global.
  use LiripipWeb.ConnCase, async: false

  alias LiripipWeb.Visitor

  defp trust(count) do
    Application.put_env(:liripip, :trusted_proxies, count)
    on_exit(fn -> Application.put_env(:liripip, :trusted_proxies, 0) end)
  end

  defp id(address, forwarded \\ []) do
    {:ok, address} = :inet.parse_strict_address(~c"#{address}")
    conn = Plug.Test.put_peer_data(build_conn(), %{address: address, port: 1234, ssl_cert: nil})
    Visitor.id(%{conn | req_headers: for(value <- forwarded, do: {"x-forwarded-for", value})})
  end

  test "ignores the header unless proxies are trusted" do
    assert id("10.0.0.1", ["1.1.1.1"]) == id("10.0.0.1")
  end

  test "takes the address the trusted proxy added, not what the visitor sent" do
    trust(1)
    assert id("10.0.0.1", ["6.6.6.6, 1.1.1.1"]) == id("1.1.1.1")
    assert id("10.0.0.1", ["6.6.6.6", "1.1.1.1"]) == id("1.1.1.1")

    trust(2)
    assert id("10.0.0.1", ["6.6.6.6, 1.1.1.1, 10.0.0.2"]) == id("1.1.1.1")
  end

  test "falls back to the connection when the header is missing or malformed" do
    trust(1)

    for forwarded <- [[], [""], ["unknown"]],
        do: assert(id("9.9.9.9", forwarded) == id("9.9.9.9"))

    trust(2)
    assert id("9.9.9.9", ["1.1.1.1"]) == id("9.9.9.9")
  end

  test "treats an IPv6 network as one visitor" do
    assert id("2001:db8:1:2::1") == id("2001:db8:1:2:ffff::9")
    refute id("2001:db8:1:2::1") == id("2001:db8:1:3::1")
  end

  test "tells IPv4 visitors apart on a server that listens on IPv6" do
    assert id("::ffff:1.2.3.4") == id("1.2.3.4")
    refute id("::ffff:1.2.3.4") == id("::ffff:1.2.3.5")
  end
end
