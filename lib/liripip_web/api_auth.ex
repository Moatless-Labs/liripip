defmodule LiripipWeb.APIAuth do
  @moduledoc """
  Plugs for the API, which knows people by the token of their device.
  """
  use LiripipWeb, :controller

  alias Liripip.Accounts
  alias Liripip.Accounts.Scope

  @doc """
  Assigns the scope and the device of the token, or answers with a 401.
  """
  def require_device(conn, _opts) do
    with [authorization] <- get_req_header(conn, "authorization"),
         [scheme, token] <- String.split(authorization, " ", parts: 2, trim: true),
         "bearer" <- String.downcase(scheme),
         {user, device} <- Accounts.get_user_and_device(String.trim(token)) do
      assign(conn, current_scope: Scope.for_user(user), device: device)
    else
      _ ->
        conn
        |> put_resp_header("www-authenticate", "Bearer")
        |> refuse(:unauthorized, "Log in to get a valid token")
    end
  end

  @doc """
  Refuses text with null characters, which JSON allows but the database doesn't.
  """
  def refuse_null_characters(conn, _opts) do
    if null_character?(conn.params),
      do: refuse(conn, :bad_request, "Text can't contain null characters"),
      else: conn
  end

  defp null_character?(text) when is_binary(text), do: String.contains?(text, <<0>>)
  defp null_character?(list) when is_list(list), do: Enum.any?(list, &null_character?/1)

  defp null_character?(%{} = map) when not is_struct(map),
    do: Enum.any?(map, fn {key, value} -> null_character?(key) or null_character?(value) end)

  defp null_character?(_), do: false

  defp refuse(conn, status, detail) do
    conn |> put_status(status) |> json(%{errors: %{detail: detail}}) |> halt()
  end
end
