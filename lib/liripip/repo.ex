defmodule Liripip.Repo do
  use Ecto.Repo,
    otp_app: :liripip,
    adapter: Ecto.Adapters.Postgres
end
