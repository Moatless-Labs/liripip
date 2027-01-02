defmodule Liripip.Accounts do
  @moduledoc """
  The Accounts context.
  """

  import Ecto.Query, warn: false
  alias Liripip.RateLimit
  alias Liripip.Reminders
  alias Liripip.Repo

  alias Liripip.Accounts.{User, UserToken, UserNotifier}

  # How many attempts are allowed, and the time in which they count.
  # Keep "Limits on repeated attempts" in README.md up to date.
  @failed_logins_per_account {10, :timer.minutes(5)}
  @logins_per_visitor {50, :timer.minutes(5)}
  @signups_per_visitor {10, :timer.hours(1)}
  @password_resets_per_email {3, :timer.hours(1)}
  @password_resets_per_visitor {20, :timer.hours(1)}
  @email_changes_per_account {10, :timer.hours(1)}
  @email_changes_per_email {3, :timer.hours(1)}
  @confirmations_per_email {3, :timer.hours(1)}

  ## Database getters

  @doc """
  Gets a user by email.

  ## Examples

      iex> get_user_by_email("foo@example.com")
      %User{}

      iex> get_user_by_email("unknown@example.com")
      nil

  """
  def get_user_by_email(email) when is_binary(email) do
    Repo.get_by(User, email: email)
  end

  @doc """
  Gets a user by email and password.

  ## Examples

      iex> get_user_by_email_and_password("foo@example.com", "correct_password")
      %User{}

      iex> get_user_by_email_and_password("foo@example.com", "invalid_password")
      nil

  """
  def get_user_by_email_and_password(email, password)
      when is_binary(email) and is_binary(password) do
    user = Repo.get_by(User, email: email)
    if User.valid_password?(user, password), do: user
  end

  @doc """
  Checks an email and password for someone who wants to log in.

  `visitor` is any term that identifies where the attempt comes from. Too many
  logins by one visitor are refused, and so are too many failures for one
  email. Emails without an account are treated the same, so a refusal doesn't
  reveal which ones exist.
  """
  def log_in(email, password, visitor) when is_binary(email) and is_binary(password) do
    # The visitor comes first, so that one who is refused can't go on to use up
    # the attempts of other people's accounts
    with :ok <- RateLimit.attempt({:log_in_visitor, visitor}, @logins_per_visitor),
         by_account = {:log_in_account, email_key(email)},
         :ok <- RateLimit.attempt(by_account, @failed_logins_per_account) do
      if user = get_user_by_email_and_password(email, password) do
        RateLimit.reset(by_account, @failed_logins_per_account)
        {:ok, user}
      else
        {:error, :invalid_credentials}
      end
    end
  end

  # The same for every spelling that finds the same account. Only the database
  # knows which those are, because its idea of lowercase depends on its locale.
  # Hashed because the text can be as long as a request may be.
  defp email_key(email) do
    %{rows: [[lowercase]]} = Repo.query!("SELECT lower($1::text)", [email], log: false)
    :crypto.hash(:sha256, lowercase)
  end

  @doc """
  Gets a single user.

  Raises `Ecto.NoResultsError` if the User does not exist.

  ## Examples

      iex> get_user!(123)
      %User{}

      iex> get_user!(456)
      ** (Ecto.NoResultsError)

  """
  def get_user!(id), do: Repo.get!(User, id)

  ## User registration

  @doc """
  Whether people can create their own accounts on this installation.
  """
  def signup_enabled?, do: Application.fetch_env!(:liripip, :signup_enabled)

  @doc """
  Registers a user, unless public signup is turned off.

  A `timezone` that is missing or unknown becomes UTC: it is detected by the
  browser, so the person signing up could not fix an error about it.

  `visitor` is any term that identifies where the signup comes from, for
  limiting how many there can be.

  If mail is on, the user is sent a link to confirm their email.

  ## Examples

      iex> register_user(%{field: value}, "Europe/Copenhagen", visitor, confirm_url_fun)
      {:ok, %User{}}

      iex> register_user(%{field: bad_value}, nil, visitor, confirm_url_fun)
      {:error, %Ecto.Changeset{}}

  """
  def register_user(attrs, timezone, visitor, confirm_url_fun) do
    # Correcting mistakes in the form doesn't use up attempts, so it must not
    # tell whether the email is taken either.
    with true <- signup_enabled?() || {:error, :signup_disabled},
         {:ok, _} <-
           %User{} |> change_user_registration(attrs) |> Ecto.Changeset.apply_action(:insert),
         :ok <- RateLimit.attempt({:sign_up_visitor, visitor}, @signups_per_visitor),
         {:ok, user} <- attrs |> new_user_changeset(timezone) |> Repo.insert() do
      # Trying to log in before having an account shouldn't keep the owner out
      RateLimit.reset({:log_in_account, email_key(user.email)}, @failed_logins_per_account)
      send_first_confirmation(user, confirm_url_fun)
      {:ok, user}
    end
  end

  # In the background, so that a slow or broken mail server doesn't get in the
  # way of signing up. The banner offers to send another one.
  defp send_first_confirmation(user, confirm_url_fun) do
    if confirmation_needed?(user) do
      key = {:confirmation_email, email_key(user.email)}
      deliver = prepare_confirmation(user, confirm_url_fun)

      Task.Supervisor.start_child(Liripip.TaskSupervisor, fn ->
        send_limited(key, @confirmations_per_email, deliver)
      end)
    end
  end

  @doc """
  Whether the user should be asked to confirm their email.
  """
  def confirmation_needed?(%User{confirmed_at: confirmed_at}),
    do: is_nil(confirmed_at) and mail_enabled?()

  @doc ~S"""
  Emails another link for confirming the user's email.

  ## Examples

      iex> request_confirmation(user, &url(~p"/users/confirm-email/#{&1}"))
      :ok

      iex> request_confirmation(confirmed_user, &url(~p"/users/confirm-email/#{&1}"))
      {:error, :not_needed}

  """
  def request_confirmation(%User{} = user, confirm_url_fun) do
    if confirmation_needed?(user) do
      key = {:confirmation_email, email_key(user.email)}

      # Prepared inside, so that refused requests don't store tokens
      send_limited(key, @confirmations_per_email, fn ->
        prepare_confirmation(user, confirm_url_fun).()
      end)
    else
      {:error, :not_needed}
    end
  end

  # Stores the token and returns a function that sends it, which doesn't need
  # the database and can run in the background
  defp prepare_confirmation(user, confirm_url_fun) do
    {encoded_token, user_token} = UserToken.build_email_token(user, "confirm")
    Repo.insert!(user_token)
    url = confirm_url_fun.(encoded_token)
    fn -> UserNotifier.deliver_confirmation_instructions(user, url) end
  end

  @doc """
  Confirms the email that the token was sent to, and uses up the token.
  """
  def confirm_user(token) do
    Repo.transact(fn ->
      with {:ok, query} <- UserToken.verify_confirm_token_query(token),
           %User{} = user <- Repo.one(query),
           {:ok, user} <- user |> User.confirm_changeset() |> Repo.update() do
        Repo.delete_all(from UserToken, where: [user_id: ^user.id, context: "confirm"])
        {:ok, user}
      else
        _ -> {:error, :invalid_token}
      end
    end)
  end

  @doc """
  Creates a user whether or not public signup is on. For administrators, who
  are trusted to know whose email it is.
  """
  def create_user(attrs, timezone \\ nil),
    do: attrs |> new_user_changeset(timezone) |> User.confirm_changeset() |> Repo.insert()

  defp new_user_changeset(attrs, timezone) do
    timezone = if User.valid_timezone?(timezone), do: timezone, else: "Etc/UTC"
    User.registration_changeset(%User{timezone: timezone}, attrs)
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking registration form changes.
  """
  def change_user_registration(%User{} = user, attrs \\ %{}) do
    User.registration_changeset(user, attrs, hash_password: false, validate_unique: false)
  end

  ## Settings

  @doc """
  Checks whether the user is in sudo mode.

  The user is in sudo mode when the last authentication was done no further
  than 20 minutes ago. The limit can be given as second argument in minutes.
  """
  def sudo_mode?(user, minutes \\ -20)

  def sudo_mode?(%User{authenticated_at: ts}, minutes) when is_struct(ts, DateTime) do
    DateTime.after?(ts, DateTime.utc_now() |> DateTime.add(minutes, :minute))
  end

  def sudo_mode?(_user, _minutes), do: false

  @doc """
  Returns an `%Ecto.Changeset{}` for changing the user email.

  See `Liripip.Accounts.User.email_changeset/3` for a list of supported options.

  ## Examples

      iex> change_user_email(user)
      %Ecto.Changeset{data: %User{}}

  """
  def change_user_email(user, attrs \\ %{}, opts \\ []) do
    User.email_changeset(user, attrs, opts)
  end

  @doc """
  Updates the user email using the given token.

  If the token matches, the user email is updated and the token is deleted. The
  token was sent to the new email, so that is confirmed as well.
  """
  def update_user_email(user, token) do
    context = "change:#{user.email}"

    Repo.transact(fn ->
      with {:ok, query} <- UserToken.verify_change_email_token_query(token, context),
           %UserToken{sent_to: email} <- Repo.one(query),
           {:ok, user} <-
             user
             |> User.email_changeset(%{email: email})
             |> User.confirm_changeset()
             |> Repo.update(),
           {_count, _result} <-
             Repo.delete_all(from(UserToken, where: [user_id: ^user.id, context: ^context])) do
        {:ok, user}
      else
        _ -> {:error, :transaction_aborted}
      end
    end)
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for changing the user timezone.
  """
  def change_user_timezone(user, attrs \\ %{}), do: User.timezone_changeset(user, attrs)

  @doc """
  Updates the user timezone. Their reminder stays at the same hour of the day.
  """
  def update_user_timezone(user, attrs) do
    Repo.transact(fn ->
      # Read again, because the given user may be from before another change
      user = Repo.one!(from u in User, where: u.id == ^user.id, lock: "FOR UPDATE")

      with {:ok, user} <- user |> User.timezone_changeset(attrs) |> Repo.update() do
        :ok = Reminders.follow_timezone(user)
        {:ok, user}
      end
    end)
  end

  @doc """
  Whether this installation can send email.
  """
  def mail_enabled?, do: Application.fetch_env!(:liripip, :mail_enabled)

  @doc ~S"""
  Changes the email of a user, after they confirm the new one if mail is on.

  Refused with `:rate_limited` after too many changes to one account, and with
  `:email_rate_limited` after too many messages to one address, which other
  people may have caused. Returns `{:error, :not_sent}` if the mail server fails.

  ## Examples

      iex> request_email_change(user, attrs, &url(~p"/users/settings/confirm-email/#{&1}"))
      {:ok, :confirmation_sent}

  """
  def request_email_change(%User{} = user, attrs, update_email_url_fun) do
    # Like at signup, mistakes don't count, but asking whether an email is taken does
    with {:ok, _} <- user |> check_new_email(attrs) |> Ecto.Changeset.apply_action(:update),
         :ok <- RateLimit.attempt({:email_change_account, user.id}, @email_changes_per_account) do
      if mail_enabled?(),
        do: send_email_change(user, attrs, update_email_url_fun),
        else:
          with(
            {:ok, _} <- update_user_email_without_confirmation(user, attrs),
            do: {:ok, :changed}
          )
    end
  end

  # Finds the mistakes that say nothing about other accounts
  defp check_new_email(user, attrs) do
    changeset = change_user_email(user, attrs, validate_unique: false)

    if Ecto.Changeset.changed?(changeset, :email),
      do: changeset,
      else: change_user_email(user, attrs)
  end

  defp send_email_change(user, attrs, update_email_url_fun) do
    with {:ok, changed} <-
           user |> change_user_email(attrs) |> Ecto.Changeset.apply_action(:update),
         by_email = {:email_change_email, email_key(changed.email)},
         :ok <-
           send_limited(by_email, @email_changes_per_email, fn ->
             deliver_user_update_email_instructions(changed, user.email, update_email_url_fun)
           end) do
      {:ok, :confirmation_sent}
    else
      {:error, {:rate_limited, seconds}} -> {:error, {:email_rate_limited, seconds}}
      {:error, reason} -> {:error, reason}
    end
  end

  # Sends an email unless its address already got too many
  defp send_limited(key, limit, deliver) do
    with :ok <- RateLimit.attempt(key, limit) do
      case deliver.() do
        {:ok, _email} ->
          :ok

        {:error, _reason} ->
          # Nothing arrived, so there is no inbox to protect
          RateLimit.reset(key, limit)
          {:error, :not_sent}
      end
    end
  end

  # For installations that cannot send mail
  defp update_user_email_without_confirmation(user, attrs) do
    user
    |> User.email_changeset(attrs)
    |> Ecto.Changeset.put_change(:confirmed_at, nil)
    |> Repo.update()
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for changing the user password.

  See `Liripip.Accounts.User.password_changeset/3` for a list of supported options.

  ## Examples

      iex> change_user_password(user)
      %Ecto.Changeset{data: %User{}}

  """
  def change_user_password(user, attrs \\ %{}, opts \\ []) do
    User.password_changeset(user, attrs, opts)
  end

  @doc """
  Updates the user password.

  Returns a tuple with the updated user, as well as a list of expired tokens.

  ## Examples

      iex> update_user_password(user, %{password: ...})
      {:ok, {%User{}, [...]}}

      iex> update_user_password(user, %{password: "too short"})
      {:error, %Ecto.Changeset{}}

  """
  def update_user_password(user, attrs),
    do: user |> User.password_changeset(attrs) |> save_password()

  defp save_password(changeset) do
    with {:ok, {user, _expired_tokens}} = result <- update_user_and_delete_all_tokens(changeset) do
      # Failed attempts at the old password shouldn't keep the owner out
      RateLimit.reset({:log_in_account, email_key(user.email)}, @failed_logins_per_account)
      result
    end
  end

  @doc """
  Sets a new password with an emailed token, which also confirms the email.

  Returns the same as `update_user_password/2`, or `{:error, :invalid_token}`.
  """
  def reset_user_password(token, attrs) do
    case get_user_by_reset_password_token(token) do
      nil ->
        {:error, :invalid_token}

      user ->
        user |> User.password_changeset(attrs) |> User.confirm_changeset() |> save_password()
    end
  end

  @doc ~S"""
  Emails a link for choosing a new password, if the email has an account.

  Always returns `:ok`, also when there is no account or when there were too
  many requests from the `visitor` or for the email. Telling them apart would
  reveal who has an account, or that someone else asked for a link.

  ## Examples

      iex> request_password_reset(email, visitor, &url(~p"/users/reset-password/#{&1}"))
      :ok

  """
  def request_password_reset(email, visitor, reset_password_url_fun) when is_binary(email) do
    with true <- mail_enabled?(),
         :ok <-
           RateLimit.attempt({:password_reset_visitor, visitor}, @password_resets_per_visitor),
         :ok <-
           RateLimit.attempt(
             {:password_reset_email, email_key(email)},
             @password_resets_per_email
           ),
         %User{} = user <- get_user_by_email(email) do
      # Sent in the background so that neither the response time nor a mail
      # failure reveals whether the address has an account.
      Task.Supervisor.start_child(Liripip.TaskSupervisor, fn ->
        deliver_user_reset_password_instructions(user, reset_password_url_fun)
      end)
    end

    :ok
  end

  @doc ~S"""
  Emails the user a link for choosing a new password.

  ## Examples

      iex> deliver_user_reset_password_instructions(user, &url(~p"/users/reset-password/#{&1}"))
      {:ok, %{to: ..., body: ...}}

  """
  def deliver_user_reset_password_instructions(%User{} = user, reset_password_url_fun)
      when is_function(reset_password_url_fun, 1) do
    {encoded_token, user_token} = UserToken.build_email_token(user, "reset_password")
    Repo.insert!(user_token)

    UserNotifier.deliver_reset_password_instructions(user, reset_password_url_fun.(encoded_token))
  end

  @doc """
  Gets the user a password reset token was sent to, or `nil` if it is not valid.

  The token is used up by `reset_user_password/2`.
  """
  def get_user_by_reset_password_token(token) do
    case UserToken.verify_reset_password_token_query(token) do
      {:ok, query} -> Repo.one(query)
      :error -> nil
    end
  end

  ## Session

  @doc """
  Generates a session token.

  Returns `nil` if the password changed since the user was loaded.
  """
  def generate_user_session_token(user) do
    {token, user_token} = UserToken.build_session_token(user)
    if insert_login_token(user, user_token), do: token
  end

  @doc """
  Gets the user with the given signed token.

  If the token is valid `{user, token_inserted_at}` is returned, otherwise `nil` is returned.
  """
  def get_user_by_session_token(token) do
    {:ok, query} = UserToken.verify_session_token_query(token)
    Repo.one(query)
  end

  @doc ~S"""
  Delivers the update email instructions to the given user.

  ## Examples

      iex> deliver_user_update_email_instructions(user, current_email, &url(~p"/users/settings/confirm-email/#{&1}"))
      {:ok, %{to: ..., body: ...}}

  """
  def deliver_user_update_email_instructions(%User{} = user, current_email, update_email_url_fun)
      when is_function(update_email_url_fun, 1) do
    {encoded_token, user_token} = UserToken.build_email_token(user, "change:#{current_email}")

    Repo.insert!(user_token)
    UserNotifier.deliver_update_email_instructions(user, update_email_url_fun.(encoded_token))
  end

  @doc """
  Deletes the signed token with the given context.
  """
  def delete_user_session_token(token) do
    Repo.delete_all(from(UserToken, where: [token: ^token, context: "session"]))
    :ok
  end

  ## Devices

  @doc """
  Logs in an app on a device, such as a phone. The same limits apply as for
  `log_in/3`.

  Takes an `email`, a `password` and a `device_name`, by which people recognize
  it in their settings. Returns a token that works until it is unused for 90
  days, is revoked, or the password changes. It can't be shown again.
  """
  def log_in_device(attrs, visitor) do
    types = %{email: :string, password: :string, device_name: :string}

    changeset =
      {%{}, types}
      |> Ecto.Changeset.cast(attrs, Map.keys(types))
      |> Ecto.Changeset.update_change(:device_name, &(&1 && String.trim(&1)))
      |> Ecto.Changeset.validate_required(Map.keys(types))
      |> Ecto.Changeset.validate_length(:device_name, max: 100)

    with {:ok, login} <- Ecto.Changeset.apply_action(changeset, :insert),
         {:ok, user} <- log_in(login.email, login.password, visitor) do
      {token, user_token} = UserToken.build_device_token(user, login.device_name)
      Repo.delete_all(from t in UserToken.expired_devices_query(), where: t.user_id == ^user.id)

      if insert_login_token(user, user_token),
        do: {:ok, token},
        else: {:error, :invalid_credentials}
    end
  end

  @doc """
  Gets the user and the device that a token belongs to, as `{user, device}`.

  Returns `nil` if the token isn't valid or not anymore.
  """
  def get_user_and_device(token) do
    with {:ok, query} <- UserToken.verify_device_token_query(token),
         %UserToken{} = device <- Repo.one(from t in query, preload: :user) do
      touch_device(device)
      {device.user, device}
    else
      _ -> nil
    end
  end

  # Once an hour is precise enough, and saves a write on most requests
  defp touch_device(device) do
    Repo.update_all(
      from(t in UserToken, where: t.id == ^device.id and t.last_used_at < ago(1, "hour")),
      set: [last_used_at: DateTime.utc_now(:second)]
    )
  end

  @doc """
  Lists the devices the user is logged in on, the last one used first.
  """
  def list_devices(%User{id: user_id}) do
    Repo.all(
      from t in UserToken.active_devices_query(),
        where: t.user_id == ^user_id,
        order_by: [desc: t.last_used_at, desc: t.id]
    )
  end

  @doc """
  Logs out one of the user's devices. Succeeds if it already is.
  """
  def log_out_device(%User{id: user_id}, device_id) do
    Repo.delete_all(from UserToken, where: [id: ^device_id, user_id: ^user_id, context: "device"])
    :ok
  end

  ## Token helper

  # Changing the password deletes all tokens, but can't see one that is still to
  # come. So this refuses if the password isn't the one that was checked. The
  # lock makes a change that comes later wait until the token is there to delete.
  defp insert_login_token(user, user_token) do
    {:ok, inserted?} =
      Repo.transact(fn ->
        unchanged = from u in User, where: u.id == ^user.id, lock: "FOR SHARE"

        if Repo.exists?(where(unchanged, hashed_password: ^user.hashed_password)) do
          Repo.insert!(user_token)
          {:ok, true}
        else
          {:ok, false}
        end
      end)

    inserted?
  end

  defp update_user_and_delete_all_tokens(changeset) do
    Repo.transact(fn ->
      with {:ok, user} <- Repo.update(changeset) do
        tokens_to_expire = Repo.all_by(UserToken, user_id: user.id)

        Repo.delete_all(from(t in UserToken, where: t.id in ^Enum.map(tokens_to_expire, & &1.id)))

        {:ok, {user, tokens_to_expire}}
      end
    end)
  end
end
