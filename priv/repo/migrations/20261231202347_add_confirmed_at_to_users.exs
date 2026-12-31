defmodule Liripip.Repo.Migrations.AddConfirmedAtToUsers do
  use Ecto.Migration

  # Nobody has checked the addresses of existing accounts, so they start out
  # unconfirmed
  def change do
    alter table(:users) do
      add :confirmed_at, :utc_datetime
    end
  end
end
