# API

For apps that work with the habits of one person, such as those for phones.
Every Liripip server has it, under `/api/v1`.

Version 1 can still change until the first release of Liripip. From then on it
only gets additions, such as new fields, endpoints and [types](#habits) of
habits, and anything that would break an app gets a new version. Ignore fields
you don't know, and expect `null` where this page mentions it.

Send these headers with each request. `Accept` makes sure that all errors are
JSON too, and `Content-Type` is only needed when there is a body.

```
Accept: application/json
Content-Type: application/json
Authorization: Bearer <token>
```

Use HTTPS. The password and the token would otherwise be readable on the way.

## Endpoints

| Request | What it does |
| --- | --- |
| [`GET /api/v1`](#check-a-server) | Tells what the server is. Needs no token |
| [`POST /api/v1/tokens`](#log-in) | Logs in. Needs no token |
| [`DELETE /api/v1/tokens/current`](#log-out) | Logs out |
| [`GET /api/v1/habits`](#list-habits) | Lists habits |
| [`POST /api/v1/habits`](#create-a-habit) | Creates a habit |
| [`GET /api/v1/habits/:id`](#habits) | Gets one habit |
| [`PATCH /api/v1/habits/:id`](#change-a-habit) | Changes a habit. `PUT` does the same |
| [`DELETE /api/v1/habits/:id`](#delete-a-habit) | Deletes a habit and its history |
| [`POST /api/v1/habits/:id/archive`](#archive-and-restore) | Archives a habit |
| [`POST /api/v1/habits/:id/restore`](#archive-and-restore) | Restores an archived habit |
| [`POST /api/v1/habits/:id/completions`](#mark-as-done) | Marks a habit as done |
| [`DELETE /api/v1/habits/:id/completions/:date`](#undo) | Takes back that it was done on a day |
| [`PUT /api/v1/sort`](#change-the-order) | Changes the order of habits |
| [`GET /api/v1/groups`](#list-groups) | Lists groups |

Creating an account, resetting a password, managing groups and statistics are
only on the website for now.

## Check a server

`GET /api/v1` shows whether an address leads to a Liripip server, before anyone
enters a password.

```json
{"data": {"name": "Liripip", "version": "0.1.0"}}
```

A server without version 1 of the API answers with a 404.

## Log in

`POST /api/v1/tokens`

```json
{"email": "me@example.com", "password": "…", "device_name": "My phone"}
```

Answers `201` with a token. It is only shown this once, so keep it in the secure
storage of the device.

```json
{"data": {"token": "hUq0…"}}
```

People see the `device_name`, of up to 100 characters, in their settings. They
can log out the device there.

A token stops working after 90 days without use, when it is revoked, and when
the password changes. Requests then get a `401`, and the app has to ask for the
password again. A wrong email or password is a `401` too.

Logins are limited together with those on the website, see
[Limits on repeated attempts](../README.md#limits-on-repeated-attempts). After
too many the answer is `429`, and its `Retry-After` header has the seconds to
wait.

## Log out

`DELETE /api/v1/tokens/current` revokes the token it is sent with, and answers
`204`.

## Habits

`GET /api/v1/habits/42` gets one habit, archived or not:

```json
{
  "data": {
    "id": 42,
    "name": "Clean the oven",
    "description": "https://example.com/manual",
    "icon": "microwave",
    "type": "interval",
    "interval_count": 3,
    "interval_unit": "month",
    "schedule": null,
    "on_weekday": null,
    "on_day": null,
    "on_week": null,
    "on_month": null,
    "group_id": null,
    "archived_at": null,
    "last_done_on": "2026-12-30",
    "due_on": "2027-03-30",
    "days_left": 90,
    "progress": 0.0,
    "color": "#217541"
  }
}
```

| Field | Meaning |
| --- | --- |
| `description` | Plain text of up to 2,000 characters, which can have several lines, or `null`. The website turns `http://` and `https://` addresses in it into links |
| `icon` | The name of an [icon](#icons), or `null` |
| `type` | `interval` if it repeats after it is done, `schedule` if it follows the [calendar](#schedules), or `once` if it is due on one day. Later versions can add others |
| `interval_count` | A number, or `null` unless the type is `interval` |
| `interval_unit` | `day`, `week`, `month` or `year`, or `null` unless the type is `interval` |
| `schedule`, `on_weekday`, `on_day`, `on_week`, `on_month` | See [schedules](#schedules). `null` unless the type is `schedule`, which uses some of them |
| `group_id` | One of the [groups](#list-groups), or `null` |
| `archived_at` | When it was archived, in UTC, or `null` |
| `last_done_on` | The latest day it was done. `null` if it was never done, which can't be with the type `interval` |
| `due_on` | The day it is due. It can only be changed if the type is `once` |
| `days_left` | Days until it is due. Negative when it is late |
| `progress` | `0` when just done, `1` when due, and more when late. If it was never done, it starts at `0` on the day it was added. With the type `once` it is `0` once it is done |
| `color` | The color of its tile on the website |

Days follow the timezone in the person's settings on the website, which may
differ from that of the device. The last three fields change at midnight there,
so load habits again on a new day.

Show a habit of a type you don't know by its name, due date and color, which all
types have.

### Schedules

A habit with the type `schedule` is due on dates that don't depend on when it was
last done:

| `schedule` | Needs | For example |
| --- | --- | --- |
| `weekly` | `on_weekday` | Every Tuesday: `2` |
| `monthly` | `on_day` | Every month on the last day: `31` |
| `monthly_weekday` | `on_week` and `on_weekday` | Every month on the first Monday: `1` and `1` |
| `yearly` | `on_month` and `on_day` | Every April 15: `4` and `15` |

`on_weekday` goes from `1` for Monday to `7` for Sunday, and `on_week` from `1` to
`5`. In months without that day or week, the last one counts. So `31` is always
the last day, and `5` the last week with that weekday.

Done early, it counts for the coming date. Done late, it counts for all dates that
were missed, and those to come stay as they are. Until then, `due_on` is the first
one that was missed.

### Icons

Icons are those of [Lucide 1.98.0](https://github.com/lucide-icons/lucide/tree/1.98.0/icons),
by the names of the files without `.svg`. Bring them along in your app, since the
API only has the names.

Former names of renamed icons are accepted, and answered with the current one. An
unknown name is a `422`. Servers of other versions can have icons that your app
doesn't know. Show such a habit without one.

### List habits

`GET /api/v1/habits` lists active habits in the order the person chose. It isn't
divided by group.

```json
{"data": […], "today": "2026-12-30", "sort": "urgency"}
```

`GET /api/v1/habits?archived=true` lists archived ones instead, the latest first.

Habits of the type `once` leave the list when they are done.
`GET /api/v1/habits?done=true` lists those, the latest first. Archived ones are
only in the list of archived habits.

### Create a habit

`POST /api/v1/habits`

```json
{"name": "Clean the oven", "interval_count": 3, "interval_unit": "month", "last_done_on": "2026-12-01"}
```

`last_done_on` is optional and is today without it. `description`, `icon`
and `group_id` are optional too. Answers `201` with the habit.

Something to do once has the type `once` and a `due_on`, which can't be in the
past. It has no interval and no `last_done_on`:

```json
{"type": "once", "name": "Renew the passport", "due_on": "2027-04-01"}
```

Something that follows the calendar has the type `schedule` and the fields of its
[schedule](#schedules). It has no `last_done_on` either, until it is marked as
done:

```json
{"type": "schedule", "name": "Pay rent", "schedule": "monthly", "on_day": 31}
```

Without a `type` it is `interval`.

Unlike other requests, repeating this one creates a second habit. If no answer
arrives, list the habits before trying again.

### Change a habit

`PATCH /api/v1/habits/42` changes the fields that are sent: `name`,
`description`, `icon`, `type`, `group_id` and those of its type. Others are
ignored. Answers with the habit.

The type can change between `interval` and `schedule`, along with the fields that
the new one needs. An interval counts from `last_done_on`, which is only used here
if the habit was never done, and is today without it. Changing to or from `once`
is a `422`.

A schedule starts on the day it is chosen or changed. Dates before that aren't
due, and being done before that doesn't count for the dates to come.

### Delete a habit

`DELETE /api/v1/habits/42` answers `204`. This can't be undone.

### Archive and restore

`POST /api/v1/habits/42/archive` and `POST /api/v1/habits/42/restore` answer with
the habit. An archived habit keeps its history, but can't be changed or marked
as done until it is restored.

### Change the order

`PUT /api/v1/sort` with one of `urgency`, `due_date`, `name` or `last_done`. This
also changes it on the website.

```json
{"sort": "due_date"}
```

## Mark as done

`POST /api/v1/habits/42/completions`

```json
{"done_on": "2026-12-30"}
```

Answers `201` with the habit and its new due date.

**This is safe to repeat.** If that day is already recorded nothing changes, and
the answer is `200`. Only offer to undo it after a `201`.

Without `done_on` it is done today. Send the day if you may repeat the request,
because "today" is another day after midnight.

Something to do once can't be done on a second day, which is a `409`.

## Undo

`DELETE /api/v1/habits/42/completions/2026-12-30` answers `200` with the habit.
This is safe to repeat as well, and does nothing if that day isn't recorded.

A habit with the type `interval` always keeps at least one completion. Removing the
only one is a `409`. Something to do once is due again after this.

## List groups

`GET /api/v1/groups` lists the groups in the person's order, including those
without habits.

```json
{"data": [{"id": 7, "name": "Kitchen"}]}
```

## Errors

| Status | Meaning |
| --- | --- |
| `400` | The request can't be read, for example because it isn't valid JSON |
| `401` | The token is missing or doesn't work anymore, or the login is wrong |
| `404` | It doesn't exist, or belongs to someone else |
| `409` | The habit is archived, it is its only completion, or something to do once is already done |
| `422` | Some fields are wrong |
| `429` | Too many logins |

A `422` has a list of messages for each wrong field:

```json
{"errors": {"done_on": ["can't be in the future"]}}
```

The others have one message, in English:

```json
{"errors": {"detail": "Not Found"}}
```
