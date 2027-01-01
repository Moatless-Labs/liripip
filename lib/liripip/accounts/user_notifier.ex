defmodule Liripip.Accounts.UserNotifier do
  import Swoosh.Email

  require Logger

  alias Liripip.Mailer

  # Delivers the email using the application mailer.
  defp deliver(recipient, subject, body) do
    email =
      new()
      |> to(recipient)
      |> from({"Liripip", Application.fetch_env!(:liripip, :mail_from)})
      |> subject(subject)
      |> text_body(body)

    case Mailer.deliver(email) do
      {:ok, _metadata} ->
        {:ok, email}

      {:error, reason} ->
        # Logged here because most callers don't tell anyone about a failure
        Logger.error(
          "Could not send the email #{inspect(subject)}: #{describe(reason, recipient)}"
        )

        {:error, reason}
    end
  end

  # Mail servers often repeat the recipient's address in their answer
  defp describe(reason, recipient) do
    reason
    |> inspect()
    |> String.replace(~r/#{Regex.escape(recipient)}/iu, "[recipient]")
  end

  @doc """
  Deliver instructions to update a user email.
  """
  def deliver_update_email_instructions(user, url) do
    deliver(user.email, "Update email instructions", """

    ==============================

    Hi #{user.email},

    You can change your email by visiting the URL below:

    #{url}

    If you didn't request this change, please ignore this.

    ==============================
    """)
  end

  @doc """
  Deliver a link that shows the address belongs to the user.
  """
  def deliver_confirmation_instructions(user, url) do
    deliver(user.email, "Confirm your email address for Liripip", """
    Hi #{user.email},

    Please confirm that this is your email address by visiting the URL below.
    It works for seven days.

    #{url}

    If you didn't create an account with Liripip, ignore this email and don't
    open the link.
    """)
  end

  @doc """
  Deliver instructions to choose a new password.
  """
  def deliver_reset_password_instructions(user, url) do
    deliver(user.email, "Reset your Liripip password", """
    Hi #{user.email},

    You can choose a new password by visiting the URL below. It works for one hour.

    #{url}

    If you didn't ask for this, you can ignore this email.
    """)
  end
end
