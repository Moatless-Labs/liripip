defmodule Liripip.Release do
  @moduledoc """
  Tasks for administrators, usable in a release where Mix is not installed:

      bin/liripip eval 'Liripip.Release.migrate()'
      bin/liripip eval 'Liripip.Release.create_user("me@example.com", "Europe/Copenhagen")'
      bin/liripip eval 'Liripip.Release.reset_password("me@example.com")'

  Passwords are generated and printed instead of taken as arguments, which
  would leave them in the shell history.
  """

  alias Liripip.Accounts

  @app :liripip

  def migrate do
    load_app()

    for repo <- Application.fetch_env!(@app, :ecto_repos) do
      {:ok, _, _} = Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, :up, all: true))
    end

    :ok
  end

  @doc """
  Creates an account, even when public signup is off.
  """
  def create_user(email, timezone \\ "Etc/UTC") do
    password = generate_password()

    with_repo(fn ->
      if Accounts.User.valid_timezone?(timezone) do
        case Accounts.create_user(%{email: email, password: password}, timezone) do
          {:ok, user} -> print_login(user, password)
          {:error, changeset} -> print_errors(changeset)
        end
      else
        IO.puts("Unknown timezone #{inspect(timezone)}. Use a name such as Europe/Copenhagen.")
        :error
      end
    end)
  end

  @doc """
  Gives an account a new password and ends its sessions.

  A page that is already open keeps working until it reconnects, because this
  runs outside the web server.
  """
  def reset_password(email) do
    password = generate_password()

    with_repo(fn ->
      case Accounts.get_user_by_email(email) do
        nil ->
          IO.puts("No account has the email #{email}.")
          :error

        user ->
          {:ok, _} = Accounts.update_user_password(user, %{password: password})
          print_login(user, password)
      end
    end)
  end

  defp generate_password, do: Base.url_encode64(:crypto.strong_rand_bytes(15))

  defp print_login(user, password) do
    IO.puts("""
    Email:    #{user.email}
    Password: #{password}

    Change this password in settings after logging in.\
    """)
  end

  defp print_errors(changeset) do
    for {field, {message, _}} <- changeset.errors, do: IO.puts("#{field} #{message}")
    :error
  end

  defp with_repo(fun) do
    load_app()
    {:ok, _} = Application.ensure_all_started(:bcrypt_elixir)
    {:ok, result, _} = Ecto.Migrator.with_repo(Liripip.Repo, fn _repo -> fun.() end)
    result
  end

  defp load_app do
    # Many platforms require SSL when connecting to the database
    {:ok, _} = Application.ensure_all_started(:ssl)
    :ok = Application.ensure_loaded(@app)
  end
end
