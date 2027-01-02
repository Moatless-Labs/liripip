# Liripip

Keep up with the things you want to do every so often, like calling a friend
or watering the plants.

Each habit is a tile. It is green when you've just done it, turns red as it
comes due, and darkens towards black after that. The most urgent tiles come
first, unless you choose another order.

The interval always counts from the **last time you did it**. If you want to
call a friend every three months and call them a month early, the next call is
due three months from that call.

A *liripipe* is the long tail of a medieval hood. Every habit trails one too:
the longer it's been, the longer the tail.

## Using it

- **Hover** over a tile to see its details, or **click** to keep them open.
- **Double-click** a tile to mark it as done today. You get ten seconds to undo.
- **Correct a mistake** later under History in the details, where you can remove past dates.
- **Sort** by urgency, due date, name, or when you last did it. Your account remembers the choice.
- **Group** habits, such as Kitchen or Health, to give each group its own section.
- **Statistics** show how often you really do something, and which habits run late most often.
- **Archive** a habit you don't need for now. It keeps its history and can be restored.
- **Follow the calendar** for things like rent, due on the last day of each month or every Tuesday.
- **One-off items** with a due date, such as renewing a passport, sit among the habits until they are done.
- **Describe** a habit with anything you need when it comes due, such as a link to book an appointment.
- **Choose an icon** for a habit to find its tile faster.
- **Get a reminder** by email at an hour you choose, on days when something is due. It's off until you turn it on in the settings.
- Open the details to record an earlier day, edit the habit, or delete it.

## Host it yourself

You need Docker with Compose.

```sh
git clone https://github.com/Moatless-Labs/liripip.git
cd liripip
cp .env.example .env   # then fill in the two required values
docker compose up -d --build
```

Liripip is now at <http://localhost:4000>. To reach it from other devices,
set `PHX_HOST` to your domain and put a reverse proxy with HTTPS in front that
sets the `X-Forwarded-Proto` header and passes WebSockets through. Plain HTTP
only works on `localhost`.

#### Behind a reverse proxy

Set `LIRIPIP_TRUSTED_PROXIES=1` when there is a reverse proxy in front.
Liripip limits how often each visitor can try to log in, and without this
setting it takes the proxy for a single visitor, so one person's mistakes can
lock everyone out.

The proxy must add the visitor's address to the end of the `X-Forwarded-For`
header, or replace the header with it. Caddy and Traefik do so by default. In
nginx, add this next to `proxy_pass`:

```nginx
proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
```

If requests pass through more than one proxy, such as a CDN and then nginx,
set it to how many there are. Each proxy after the first must then **add** to
the header. The nginx line above does. Caddy and Traefik replace it unless they
trust the proxy before them: set `trusted_proxies` in Caddy, or
`forwardedHeaders.trustedIPs` in Traefik, to that proxy's addresses.

Leave the setting at `0` when there is no proxy: visitors could otherwise make
up an address and avoid the limits. Liripip logs a warning when the setting
doesn't match what it receives.

#### Upgrading

Run `git pull` and `docker compose up -d --build`. If your `.env` is from before
`LIRIPIP_TRUSTED_PROXIES` existed and you use a reverse proxy, add it as
described above.

The database is in the `db` volume; back it up with:

```sh
docker compose exec db pg_dump -U liripip liripip > backup.sql
```

### Accounts

Set `LIRIPIP_SIGNUP_ENABLED=false` to close public signup. You can still
create accounts, and reset forgotten passwords, from the command line. Both
print a new password:

```sh
docker compose exec app bin/liripip eval 'Liripip.Release.create_user("me@example.com", "Europe/Copenhagen")'
docker compose exec app bin/liripip eval 'Liripip.Release.reset_password("me@example.com")'
```

### Limits on repeated attempts

| What | Limit |
| --- | --- |
| Failed logins to one account | 10 in 5 minutes |
| Logins by one visitor | 50 in 5 minutes |
| Signups by one visitor | 10 in an hour |
| Password reset emails to one address | 3 in an hour |
| Password resets asked for by one visitor | 20 in an hour |
| Email changes by one account | 10 in an hour |
| Email change messages to one address | 3 in an hour |
| Confirmation messages to one address | 3 in an hour |

Logins include those of apps. The time runs from the first attempt. After too many, people are told how long
is left.

A visitor is one IPv4 address, or one IPv6 `/64` network. Logging in or
choosing a new password clears the failed logins to that account. Password
resets over the limit look like any other, but no email is sent.

The counts are kept in memory. Restarting Liripip clears them, and several
copies running side by side would each count on their own.

### Settings

| Variable | Default | |
| --- | --- | --- |
| `SECRET_KEY_BASE` | required | Signs cookies. Changing it logs everyone out of the website, but not out of [apps](#apps). |
| `POSTGRES_PASSWORD` | required | Only used when the database is first created. Letters and digits only. |
| `PHX_HOST` | `localhost` | The domain people visit |
| `LIRIPIP_PORT` | `4000` | The port on this machine |
| `LIRIPIP_SIGNUP_ENABLED` | `true` | Whether anyone can create an account |
| `LIRIPIP_TRUSTED_PROXIES` | `0` | How many [reverse proxies](#behind-a-reverse-proxy) are in front |
| `SMTP_HOST` | none | Turns on password resets and reminders by email, and asks people to confirm their address |
| `SMTP_PORT` | `587` | |
| `SMTP_USERNAME`, `SMTP_PASSWORD` | none | |
| `SMTP_SSL` | `false` | `true` for servers that use TLS from the start, usually on port 465 |
| `SMTP_STARTTLS` | `true` | `false` sends mail unencrypted; only for a server on your own network |
| `MAIL_FROM` | `liripip@localhost` | The sender's address |

Any SMTP server works for email. With [Resend](https://resend.com), for example,
verify a domain there, create an API key with sending access, and use:

```
SMTP_HOST=smtp.resend.com
SMTP_PORT=587
SMTP_USERNAME=resend
SMTP_PASSWORD=your API key
MAIL_FROM=liripip@mail.example.com
```

The username really is `resend`, and the sender has to be on the domain you
verified. For port 465, also set `SMTP_SSL=true`. If an email can't be sent, the
app's log says why.

Everyone who turns on reminders gets up to one email a day. Mail services often
limit how many you can send: with Resend's free plan it is 100 a day, and
password resets count too. Reminders that can't be sent are tried again for
three hours, but not after midnight.

## Apps

Apps can use the [API](docs/api.md) of any Liripip server. They log in with your
email and password, and get a token of their own that you can revoke in your
settings. Changing or resetting your password revokes all of them.

## Development

You need Elixir 1.18, Erlang/OTP 28, and PostgreSQL with a `postgres` user
whose password is `postgres`.

```sh
mix setup        # dependencies, database and assets
mix phx.server   # http://localhost:4000
mix precommit    # what to run before committing
```

The rules live in `lib/liripip/habits.ex` and the modules beside it. The pages
in `lib/liripip_web` call into them and hold no rules of their own, so that an
API can share them later.

## Contributing

Bug reports and ideas are welcome. Code from others has to wait for a contributor
licence agreement, see [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[AGPL-3.0](LICENSE). If you run a modified version for others over a network,
you have to offer them its source code. The bundled fonts are under the
[SIL Open Font License](priv/static/fonts), and the icons of habits come from
[Lucide](https://lucide.dev) under [its licenses](priv/licenses/lucide.txt).
