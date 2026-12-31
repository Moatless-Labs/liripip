defmodule Liripip.AccountsTest do
  use Liripip.DataCase

  alias Liripip.Accounts

  import Liripip.AccountsFixtures
  alias Liripip.Accounts.{User, UserToken}

  describe "get_user_by_email/1" do
    test "does not return the user if the email does not exist" do
      refute Accounts.get_user_by_email("unknown@example.com")
    end

    test "returns the user if the email exists" do
      %{id: id} = user = user_fixture()
      assert %User{id: ^id} = Accounts.get_user_by_email(user.email)
    end
  end

  describe "get_user_by_email_and_password/2" do
    test "does not return the user if the email does not exist" do
      refute Accounts.get_user_by_email_and_password("unknown@example.com", "hello world!")
    end

    test "does not return the user if the password is not valid" do
      user = user_fixture()
      refute Accounts.get_user_by_email_and_password(user.email, "invalid")
    end

    test "returns the user if the email and password are valid" do
      %{id: id} = user = user_fixture()

      assert %User{id: ^id} =
               Accounts.get_user_by_email_and_password(user.email, valid_user_password())
    end
  end

  describe "get_user!/1" do
    test "raises if id is invalid" do
      assert_raise Ecto.NoResultsError, fn ->
        Accounts.get_user!(-1)
      end
    end

    test "returns the user with the given id" do
      %{id: id} = user = user_fixture()
      assert %User{id: ^id} = Accounts.get_user!(user.id)
    end
  end

  describe "log_in/3" do
    setup do
      %{user: user_fixture(), visitor: make_ref()}
    end

    defp fail(email, visitor, times) do
      for _ <- 1..times, do: Accounts.log_in(email, "wrong", visitor)
      Accounts.log_in(email, "wrong", visitor)
    end

    test "returns the user or says the credentials are wrong", %{user: user, visitor: visitor} do
      assert {:ok, %{id: id}} = Accounts.log_in(user.email, valid_user_password(), visitor)
      assert id == user.id
      assert {:error, :invalid_credentials} = Accounts.log_in(user.email, "wrong", visitor)
    end

    test "refuses an account after 10 failures, from anywhere", %{user: user, visitor: visitor} do
      assert {:error, :invalid_credentials} = fail(user.email, visitor, 9)
      email = String.upcase(user.email)

      assert {:error, {:rate_limited, seconds}} =
               Accounts.log_in(email, valid_user_password(), make_ref())

      assert seconds in 295..300

      # Other accounts are not affected
      other = user_fixture()
      assert {:ok, _} = Accounts.log_in(other.email, valid_user_password(), visitor)
    end

    test "counts every spelling that finds the account together", %{visitor: visitor} do
      user = user_fixture(email: "i#{unique_user_email()}")
      lookalike = String.replace_prefix(user.email, "i", "İ")
      # Depends on the locale of the database
      same_account? = Accounts.get_user_by_email(lookalike) != nil

      fail(user.email, visitor, 9)
      result = Accounts.log_in(lookalike, "wrong", visitor)
      assert match?({:error, {:rate_limited, _}}, result) == same_account?
    end

    test "keeps little in memory for a huge email", %{visitor: visitor} do
      huge = "a" <> String.duplicate("\u0301", 100_000)
      before = :ets.info(Liripip.RateLimit, :memory)
      Accounts.log_in(huge, "wrong", visitor)
      assert (:ets.info(Liripip.RateLimit, :memory) - before) * 8 < 50_000
    end

    test "treats emails without an account the same" do
      assert {:error, {:rate_limited, _}} = fail(unique_user_email(), make_ref(), 10)
    end

    test "refuses a visitor after 50 logins to any account", %{user: user, visitor: visitor} do
      for _ <- 1..50, do: Accounts.log_in(unique_user_email(), "wrong", visitor)

      assert {:error, {:rate_limited, _}} =
               Accounts.log_in(user.email, valid_user_password(), visitor)

      assert {:ok, _} = Accounts.log_in(user.email, valid_user_password(), make_ref())
    end

    test "forgets an account's failures after a success", %{user: user, visitor: visitor} do
      fail(user.email, visitor, 8)
      assert {:ok, _} = Accounts.log_in(user.email, valid_user_password(), visitor)
      assert {:error, :invalid_credentials} = fail(user.email, visitor, 8)
    end

    test "allows the owner in again after a password change", %{user: user, visitor: visitor} do
      fail(user.email, visitor, 10)
      {:ok, _} = Accounts.update_user_password(user, %{password: "a brand new one"})
      assert {:ok, _} = Accounts.log_in(user.email, "a brand new one", visitor)
    end
  end

  describe "register_user/3" do
    test "refuses a visitor after 10 signups" do
      visitor = make_ref()

      for _ <- 1..10,
          do: {:ok, _} = Accounts.register_user(valid_user_attributes(), nil, visitor, & &1)

      attrs = valid_user_attributes()

      assert {:error, {:rate_limited, seconds}} =
               Accounts.register_user(attrs, nil, visitor, & &1)

      assert seconds in 3595..3600
      refute Accounts.get_user_by_email(attrs.email)
      assert {:ok, _} = Accounts.register_user(attrs, nil, make_ref(), & &1)
    end

    test "sends a confirmation link" do
      {:ok, user} =
        Accounts.register_user(valid_user_attributes(), nil, make_ref(), &"[TOKEN]#{&1}[TOKEN]")

      refute user.confirmed_at
      assert_receive {:email, %{text_body: body} = email}, 1_000
      assert email.to == [{"", user.email}]
      [_, token, _] = String.split(body, "[TOKEN]")
      assert {:ok, %{confirmed_at: %DateTime{}}} = Accounts.confirm_user(token)
    end

    test "forgets failed logins from before the account existed" do
      attrs = valid_user_attributes()
      for _ <- 1..11, do: Accounts.log_in(attrs.email, "wrong", make_ref())
      assert {:ok, _} = Accounts.register_user(attrs, nil, make_ref(), & &1)
      assert {:ok, _} = Accounts.log_in(attrs.email, attrs.password, make_ref())
    end

    test "doesn't say that an email is taken without counting it" do
      attrs = %{email: user_fixture().email, password: "short"}
      assert {:error, changeset} = Accounts.register_user(attrs, nil, make_ref(), & &1)
      assert Map.keys(errors_on(changeset)) == [:password]
    end

    test "counts taken emails but not incomplete forms" do
      visitor = make_ref()
      taken = valid_user_attributes(email: user_fixture().email)

      for _ <- 1..11 do
        assert {:error, %Ecto.Changeset{}} =
                 Accounts.register_user(%{email: "x", password: "short"}, nil, visitor, & &1)
      end

      for _ <- 1..10,
          do: {:error, %Ecto.Changeset{}} = Accounts.register_user(taken, nil, visitor, & &1)

      assert {:error, {:rate_limited, _}} = Accounts.register_user(taken, nil, visitor, & &1)
    end
  end

  describe "create_user/2" do
    test "requires email to be set" do
      {:error, changeset} = Accounts.create_user(%{})

      assert %{email: ["can't be blank"]} = errors_on(changeset)
    end

    test "validates email when given" do
      {:error, changeset} = Accounts.create_user(%{email: "not valid"})

      assert %{email: ["must have the @ sign and no spaces"]} = errors_on(changeset)
    end

    test "validates maximum values for email for security" do
      too_long = String.duplicate("db", 100)
      {:error, changeset} = Accounts.create_user(%{email: too_long})
      assert "should be at most 160 character(s)" in errors_on(changeset).email
    end

    test "validates email uniqueness" do
      %{email: email} = user_fixture()
      {:error, changeset} = Accounts.create_user(%{email: email})
      assert "has already been taken" in errors_on(changeset).email

      # Now try with the uppercased email too, to check that email case is ignored.
      {:error, changeset} = Accounts.create_user(%{email: String.upcase(email)})
      assert "has already been taken" in errors_on(changeset).email
    end

    test "requires a password of reasonable length" do
      {:error, changeset} = Accounts.create_user(%{email: unique_user_email()})
      assert %{password: ["can't be blank"]} = errors_on(changeset)

      {:error, changeset} = Accounts.create_user(valid_user_attributes(password: "short"))
      assert %{password: ["should be at least 12 character(s)"]} = errors_on(changeset)
    end

    test "falls back to UTC when the timezone is missing or unknown" do
      for {given, saved} <- [
            {nil, "Etc/UTC"},
            {"Mars/Olympus", "Etc/UTC"},
            {"Asia/Seoul", "Asia/Seoul"},
            # Some browsers report older names
            {"Asia/Calcutta", "Asia/Calcutta"}
          ] do
        assert {:ok, %{timezone: ^saved}} = Accounts.create_user(valid_user_attributes(), given)
      end
    end

    test "registers users with a hashed password" do
      email = unique_user_email()
      {:ok, user} = Accounts.create_user(valid_user_attributes(email: email))
      assert user.email == email
      assert is_binary(user.hashed_password)
      assert is_nil(user.password)
    end
  end

  describe "request_confirmation/2 and confirm_user/1" do
    setup do
      user = unconfirmed_user_fixture()
      %{user: user, token: confirmation_token(user)}
    end

    defp confirmation_token(user) do
      :ok = Accounts.request_confirmation(user, &"[TOKEN]#{&1}[TOKEN]")
      assert_received {:email, %{text_body: body}}
      [_, token, _] = String.split(body, "[TOKEN]")
      token
    end

    test "every link that was sent works, but only one time", %{user: user, token: token} do
      second = confirmation_token(user)
      assert {:ok, %{confirmed_at: %DateTime{}}} = Accounts.confirm_user(token)
      assert Accounts.confirm_user(token) == {:error, :invalid_token}
      assert Accounts.confirm_user(second) == {:error, :invalid_token}
    end

    test "altered and expired links confirm nothing", %{user: user, token: token} do
      assert Accounts.confirm_user("oops") == {:error, :invalid_token}
      assert Accounts.confirm_user(String.reverse(token)) == {:error, :invalid_token}

      old = DateTime.add(DateTime.utc_now(:second), -8, :day)
      Repo.update_all(UserToken, set: [inserted_at: old])
      assert Accounts.confirm_user(token) == {:error, :invalid_token}
      refute Repo.reload(user).confirmed_at
    end

    test "a link doesn't confirm an address that was entered later", context do
      %{user: user, token: token} = context
      user |> Ecto.Changeset.change(email: unique_user_email()) |> Repo.update!()
      assert Accounts.confirm_user(token) == {:error, :invalid_token}
    end

    test "other links can't be used to confirm", %{user: user} do
      reset = extract_user_token(&Accounts.deliver_user_reset_password_instructions(user, &1))
      assert Accounts.confirm_user(reset) == {:error, :invalid_token}
    end

    test "sends 3 links in an hour, and none when confirmed", %{user: user} do
      for _ <- 1..2, do: confirmation_token(user)
      assert {:error, {:rate_limited, _}} = Accounts.request_confirmation(user, & &1)
      assert Repo.aggregate(UserToken, :count) == 3
      assert Accounts.request_confirmation(user_fixture(), & &1) == {:error, :not_needed}
      refute_received {:email, _}
    end
  end

  describe "sudo_mode?/2" do
    test "validates the authenticated_at time" do
      now = DateTime.utc_now()

      assert Accounts.sudo_mode?(%User{authenticated_at: DateTime.utc_now()})
      assert Accounts.sudo_mode?(%User{authenticated_at: DateTime.add(now, -19, :minute)})
      refute Accounts.sudo_mode?(%User{authenticated_at: DateTime.add(now, -21, :minute)})

      # minute override
      refute Accounts.sudo_mode?(
               %User{authenticated_at: DateTime.add(now, -11, :minute)},
               -10
             )

      # not authenticated
      refute Accounts.sudo_mode?(%User{})
    end
  end

  describe "change_user_email/3" do
    test "returns a user changeset" do
      assert %Ecto.Changeset{} = changeset = Accounts.change_user_email(%User{})
      assert changeset.required == [:email]
    end
  end

  describe "deliver_user_update_email_instructions/3" do
    setup do
      %{user: user_fixture()}
    end

    test "sends token through notification", %{user: user} do
      token =
        extract_user_token(fn url ->
          Accounts.deliver_user_update_email_instructions(user, "current@example.com", url)
        end)

      {:ok, token} = Base.url_decode64(token, padding: false)
      assert user_token = Repo.get_by(UserToken, token: :crypto.hash(:sha256, token))
      assert user_token.user_id == user.id
      assert user_token.sent_to == user.email
      assert user_token.context == "change:current@example.com"
    end
  end

  describe "update_user_email/2" do
    setup do
      user = unconfirmed_user_fixture()
      email = unique_user_email()

      token =
        extract_user_token(fn url ->
          Accounts.deliver_user_update_email_instructions(%{user | email: email}, user.email, url)
        end)

      %{user: user, token: token, email: email}
    end

    test "updates the email with a valid token", %{user: user, token: token, email: email} do
      assert {:ok, %{email: ^email}} = Accounts.update_user_email(user, token)
      changed_user = Repo.get!(User, user.id)
      assert changed_user.email != user.email
      assert changed_user.email == email
      assert changed_user.confirmed_at
      refute Repo.get_by(UserToken, user_id: user.id)
    end

    test "does not update email with invalid token", %{user: user} do
      assert Accounts.update_user_email(user, "oops") ==
               {:error, :transaction_aborted}

      assert Repo.get!(User, user.id).email == user.email
      assert Repo.get_by(UserToken, user_id: user.id)
    end

    test "does not update email if user email changed", %{user: user, token: token} do
      assert Accounts.update_user_email(%{user | email: "current@example.com"}, token) ==
               {:error, :transaction_aborted}

      assert Repo.get!(User, user.id).email == user.email
      assert Repo.get_by(UserToken, user_id: user.id)
    end

    test "does not update email if token expired", %{user: user, token: token} do
      {1, nil} = Repo.update_all(UserToken, set: [inserted_at: ~N[2020-01-01 00:00:00]])

      assert Accounts.update_user_email(user, token) ==
               {:error, :transaction_aborted}

      assert Repo.get!(User, user.id).email == user.email
      assert Repo.get_by(UserToken, user_id: user.id)
    end
  end

  describe "request_email_change/3" do
    defp change_email(user, email),
      do: Accounts.request_email_change(user, %{email: email}, & &1)

    test "sends 3 messages to one address, whoever asks" do
      email = unique_user_email()

      for _ <- 1..3 do
        assert change_email(user_fixture(), email) == {:ok, :confirmation_sent}
        assert_received {:email, %{to: [{_, ^email}]}}
      end

      assert {:error, {:email_rate_limited, _}} = change_email(user_fixture(), email)
      refute_received {:email, _}
    end

    test "refuses an account after 10 changes, not counting mistakes" do
      user = user_fixture()
      taken = user_fixture().email

      for _ <- 1..11 do
        assert {:error, %Ecto.Changeset{}} = change_email(user, "oops")
        assert {:error, changeset} = change_email(user, user.email)
        assert %{email: ["did not change"]} = errors_on(changeset)
      end

      for _ <- 1..10 do
        assert {:error, changeset} = change_email(user, taken)
        assert %{email: ["has already been taken"]} = errors_on(changeset)
      end

      assert {:error, {:rate_limited, _}} = change_email(user, taken)
      assert {:ok, _} = change_email(user_fixture(), unique_user_email())
    end
  end

  describe "change_user_password/3" do
    test "returns a user changeset" do
      assert %Ecto.Changeset{} = changeset = Accounts.change_user_password(%User{})
      assert changeset.required == [:password]
    end

    test "allows fields to be set" do
      changeset =
        Accounts.change_user_password(
          %User{},
          %{
            "password" => "new valid password"
          },
          hash_password: false
        )

      assert changeset.valid?
      assert get_change(changeset, :password) == "new valid password"
      assert is_nil(get_change(changeset, :hashed_password))
    end
  end

  describe "update_user_password/2" do
    setup do
      %{user: user_fixture()}
    end

    test "validates password", %{user: user} do
      {:error, changeset} =
        Accounts.update_user_password(user, %{
          password: "not valid",
          password_confirmation: "another"
        })

      assert %{
               password: ["should be at least 12 character(s)"],
               password_confirmation: ["does not match password"]
             } = errors_on(changeset)
    end

    test "validates maximum values for password for security", %{user: user} do
      too_long = String.duplicate("db", 100)

      {:error, changeset} =
        Accounts.update_user_password(user, %{password: too_long})

      assert "should be at most 72 character(s)" in errors_on(changeset).password
    end

    test "updates the password", %{user: user} do
      {:ok, {user, expired_tokens}} =
        Accounts.update_user_password(user, %{
          password: "new valid password"
        })

      assert expired_tokens == []
      assert is_nil(user.password)
      assert Accounts.get_user_by_email_and_password(user.email, "new valid password")
    end

    test "deletes all tokens for the given user", %{user: user} do
      _ = Accounts.generate_user_session_token(user)

      {:ok, {_, _}} =
        Accounts.update_user_password(user, %{
          password: "new valid password"
        })

      refute Repo.get_by(UserToken, user_id: user.id)
    end
  end

  describe "reset_user_password/2" do
    setup do
      user = unconfirmed_user_fixture()

      token =
        extract_user_token(&Accounts.deliver_user_reset_password_instructions(user, &1))

      %{user: user, token: token}
    end

    test "changes the password and confirms the email, once", %{user: user, token: token} do
      attrs = %{password: "a brand new one"}
      assert {:ok, {%{confirmed_at: %DateTime{}}, _}} = Accounts.reset_user_password(token, attrs)
      assert Accounts.get_user_by_email_and_password(user.email, "a brand new one")
      assert Accounts.reset_user_password(token, attrs) == {:error, :invalid_token}
    end

    test "confirms nothing when the password is refused", %{user: user, token: token} do
      assert {:error, %Ecto.Changeset{}} = Accounts.reset_user_password(token, %{password: "x"})
      refute Repo.reload(user).confirmed_at
    end
  end

  describe "generate_user_session_token/1" do
    setup do
      %{user: user_fixture()}
    end

    test "generates a token", %{user: user} do
      token = Accounts.generate_user_session_token(user)
      assert user_token = Repo.get_by(UserToken, token: token)
      assert user_token.context == "session"
      assert user_token.authenticated_at != nil

      # Creating the same token for another user should fail
      assert_raise Ecto.ConstraintError, fn ->
        Repo.insert!(%UserToken{
          token: user_token.token,
          user_id: user_fixture().id,
          context: "session"
        })
      end
    end

    test "duplicates the authenticated_at of given user in new token", %{user: user} do
      user = %{user | authenticated_at: DateTime.add(DateTime.utc_now(:second), -3600)}
      token = Accounts.generate_user_session_token(user)
      assert user_token = Repo.get_by(UserToken, token: token)
      assert user_token.authenticated_at == user.authenticated_at
      assert DateTime.compare(user_token.inserted_at, user.authenticated_at) == :gt
    end
  end

  describe "get_user_by_session_token/1" do
    setup do
      user = user_fixture()
      token = Accounts.generate_user_session_token(user)
      %{user: user, token: token}
    end

    test "returns user by token", %{user: user, token: token} do
      assert {session_user, token_inserted_at} = Accounts.get_user_by_session_token(token)
      assert session_user.id == user.id
      assert session_user.authenticated_at != nil
      assert token_inserted_at != nil
    end

    test "does not return user for invalid token" do
      refute Accounts.get_user_by_session_token("oops")
    end

    test "does not return user for expired token", %{token: token} do
      dt = ~N[2020-01-01 00:00:00]
      {1, nil} = Repo.update_all(UserToken, set: [inserted_at: dt, authenticated_at: dt])
      refute Accounts.get_user_by_session_token(token)
    end
  end

  describe "delete_user_session_token/1" do
    test "deletes the token" do
      user = user_fixture()
      token = Accounts.generate_user_session_token(user)
      assert Accounts.delete_user_session_token(token) == :ok
      refute Accounts.get_user_by_session_token(token)
    end
  end

  describe "inspect/2 for the User module" do
    test "does not include password" do
      refute inspect(%User{password: "123456"}) =~ "password: \"123456\""
    end
  end
end
