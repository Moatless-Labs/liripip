defmodule LiripipWeb.Visitor do
  @moduledoc """
  Tells visitors apart by network address, for limiting repeated attempts.

  Behind a reverse proxy every connection comes from the proxy, which passes on
  the real address in the `X-Forwarded-For` header. Anyone can send that header,
  so it is only used when `:trusted_proxies` says how many proxies there are.
  Each proxy adds the address it was contacted from to the end, so with two
  proxies the second address from the end is the visitor's.
  """

  import Bitwise
  require Logger

  @doc """
  An identifier for the visitor's network. In a LiveView, only call it on mount.
  """
  def id(%Plug.Conn{} = conn), do: id(Plug.Conn.get_peer_data(conn), conn.req_headers)

  def id(%Phoenix.LiveView.Socket{} = socket) do
    id(
      Phoenix.LiveView.get_connect_info(socket, :peer_data),
      Phoenix.LiveView.get_connect_info(socket, :x_headers) || []
    )
  end

  defp id(peer_data, headers) do
    trusted = Application.fetch_env!(:liripip, :trusted_proxies)
    forwarded = for {"x-forwarded-for", value} <- headers, do: value
    addresses = forwarded |> Enum.join(",") |> String.split(",", trim: true)
    warn_if_misconfigured(length(addresses), trusted)

    network(forwarded_address(addresses, trusted) || peer_data.address)
  end

  defp forwarded_address(_addresses, 0), do: nil

  defp forwarded_address(addresses, trusted) do
    address = addresses |> Enum.at(-trusted, "") |> String.trim() |> String.to_charlist()

    case :inet.parse_strict_address(address) do
      {:ok, address} -> address
      {:error, _} -> nil
    end
  end

  defp warn_if_misconfigured(count, 0) when count > 0 do
    warn_once("""
    A request has an X-Forwarded-For header, but LIRIPIP_TRUSTED_PROXIES is 0. \
    If Liripip is behind a reverse proxy, all visitors now count as one and can \
    lock each other out. See "Behind a reverse proxy" in README.md.\
    """)
  end

  defp warn_if_misconfigured(count, trusted) when count < trusted do
    warn_once("""
    LIRIPIP_TRUSTED_PROXIES is #{trusted}, but a request passed through only #{count}, \
    going by its X-Forwarded-For header. If this is how visitors reach Liripip, they \
    count as one and can lock each other out. See "Behind a reverse proxy" in README.md.\
    """)
  end

  defp warn_if_misconfigured(_count, _trusted), do: :ok

  # Visitors can cause these warnings, so they must not be able to fill the log
  defp warn_once(message) do
    unless :persistent_term.get(__MODULE__, false) do
      :persistent_term.put(__MODULE__, true)
      Logger.warning(message)
    end
  end

  # An IPv4 address, in the form it has on a server that listens on IPv6
  defp network({0, 0, 0, 0, 0, 0xFFFF, high, low}),
    do: {high >>> 8, high &&& 0xFF, low >>> 8, low &&& 0xFF}

  # A single visitor usually has a whole /64 to pick addresses from
  defp network({a, b, c, d, _, _, _, _}), do: {:ipv6, a, b, c, d}
  defp network(address), do: address
end
