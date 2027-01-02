defmodule Liripip.MailSettingsTest do
  # Not async: environment variables are global
  use ExUnit.Case, async: false

  @required %{
    "DATABASE_URL" => "ecto://user:password@localhost/liripip",
    "SECRET_KEY_BASE" => "secret",
    "SMTP_HOST" => "smtp.example.com",
    "MAIL_FROM" => "liripip@example.com",
    "SMTP_USERNAME" => nil,
    "SMTP_PASSWORD" => nil
  }

  # What the production settings become for the library that sends the email,
  # which raises for values that it can't use
  defp smtp_options(env \\ %{}) do
    env = Map.merge(@required, env)
    before = Map.new(env, fn {name, _} -> {name, System.get_env(name)} end)
    on_exit(fn -> System.put_env(before) end)
    System.put_env(env)

    "config/runtime.exs"
    |> Config.Reader.read!(env: :prod)
    |> get_in([:liripip, Liripip.Mailer])
    |> Swoosh.Adapters.SMTP.gen_smtp_config()
  end

  test "a mail server without a login needs no username" do
    for env <- [%{}, %{"SMTP_USERNAME" => "", "SMTP_PASSWORD" => ""}],
        do: assert(smtp_options(env)[:auth] == :never)
  end

  test "a username turns on the login" do
    options = smtp_options(%{"SMTP_USERNAME" => "resend", "SMTP_PASSWORD" => "key"})
    assert options[:auth] == :always
    assert options[:username] == "resend"
    assert options[:password] == "key"
  end
end
