defmodule LiripipWeb.API.TokenController do
  use LiripipWeb, :controller

  alias Liripip.Accounts
  alias LiripipWeb.Visitor

  action_fallback LiripipWeb.API.FallbackController

  def create(conn, params) do
    with {:ok, token} <- Accounts.log_in_device(params, Visitor.id(conn)) do
      conn |> put_status(:created) |> json(%{data: %{token: token}})
    end
  end

  def delete(conn, _params) do
    %{current_scope: scope, device: device} = conn.assigns
    :ok = Accounts.log_out_device(scope.user, device.id)
    send_resp(conn, :no_content, "")
  end
end
