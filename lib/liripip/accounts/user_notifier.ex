defmodule Liripip.Accounts.UserNotifier do
  import Swoosh.Email

  require Logger

  alias Liripip.Mailer

  # Delivers the email using the application mailer.
  defp deliver(recipient, subject, body, headers \\ %{}) do
    email =
      new()
      |> to(recipient)
      |> from({"Liripip", Application.fetch_env!(:liripip, :mail_from)})
      |> subject(subject)
      |> text_body(body)
      |> Map.put(:headers, headers)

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

  @doc """
  Deliver a list of the habits that are due, in the given order.

  The subject leaves out their names, since it may show on a locked screen.
  """
  def deliver_reminder(user, habits, app_url, turn_off_url) do
    subject =
      case length(habits) do
        1 -> "1 habit is due"
        count -> "#{count} habits are due"
      end

    body = """
    #{subject}:

    #{Enum.map_join(habits, "\n", &"- #{&1.name} (#{due(&1.urgency)})")}

    Open Liripip:
    #{app_url}

    You get this email on days when something is due, because you turned on
    reminders. To turn them off, visit:
    #{turn_off_url}
    """

    # Lets mail programs offer an "Unsubscribe" button, see RFC 8058
    deliver(user.email, subject, body, %{
      "List-Unsubscribe" => "<#{turn_off_url}>",
      "List-Unsubscribe-Post" => "List-Unsubscribe=One-Click"
    })
  end

  defp due(%{days_left: 0}), do: "due today"
  defp due(%{days_left: -1}), do: "1 day overdue"
  defp due(%{days_left: days}), do: "#{-days} days overdue"
end
