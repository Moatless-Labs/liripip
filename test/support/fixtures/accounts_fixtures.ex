defmodule Liripip.AccountsFixtures do
  @moduledoc """
  This module defines test helpers for creating
  entities via the `Liripip.Accounts` context.
  """

  import Ecto.Query

  alias Liripip.Accounts
  alias Liripip.Accounts.Scope

  def unique_user_email, do: "user#{System.unique_integer()}@example.com"
  def valid_user_password, do: "hello world!"

  def valid_user_attributes(attrs \\ %{}) do
    Enum.into(attrs, %{
      email: unique_user_email(),
      password: valid_user_password()
    })
  end

  def user_fixture(attrs \\ %{}) do
    {:ok, user} =
      attrs
      |> valid_user_attributes()
      |> Accounts.create_user()

    user
  end

  @doc """
  A user who signed up but hasn't opened the link in the confirmation email.
  """
  def unconfirmed_user_fixture(attrs \\ %{}) do
    attrs |> user_fixture() |> Ecto.Changeset.change(confirmed_at: nil) |> Liripip.Repo.update!()
  end

  @doc """
  Changes the password as soon as this process has read the user from the
  database, so between checking the old password and what comes after.
  """
  def change_password_during_login(user) do
    test = self()
    handler = {__MODULE__, make_ref()}

    :telemetry.attach(
      handler,
      [:liripip, :repo, :query],
      fn _event, _measurements, metadata, _config ->
        if self() == test and metadata.source == "users" do
          :telemetry.detach(handler)
          {:ok, _} = Accounts.update_user_password(user, %{password: "a brand new one"})
          send(test, :password_changed)
        end
      end,
      nil
    )
  end

  @doc """
  Logs the user in on a device and returns its token for the API.
  """
  def device_token_fixture(user, device_name \\ "Phone") do
    attrs = %{email: user.email, password: valid_user_password(), device_name: device_name}
    {:ok, token} = Accounts.log_in_device(attrs, make_ref())
    token
  end

  def user_scope_fixture do
    user = user_fixture()
    user_scope_fixture(user)
  end

  def user_scope_fixture(user) do
    Scope.for_user(user)
  end

  def extract_user_token(fun) do
    {:ok, captured_email} = fun.(&"[TOKEN]#{&1}[TOKEN]")
    [_, token | _] = String.split(captured_email.text_body, "[TOKEN]")
    token
  end

  def override_token_authenticated_at(token, authenticated_at) when is_binary(token) do
    Liripip.Repo.update_all(
      from(t in Accounts.UserToken,
        where: t.token == ^token
      ),
      set: [authenticated_at: authenticated_at]
    )
  end

  def offset_user_token(token, amount_to_add, unit) do
    dt = DateTime.add(DateTime.utc_now(:second), amount_to_add, unit)

    Liripip.Repo.update_all(
      from(ut in Accounts.UserToken, where: ut.token == ^token),
      set: [inserted_at: dt, authenticated_at: dt]
    )
  end
end
