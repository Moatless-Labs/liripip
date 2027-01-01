defmodule LiripipWeb.HabitLive.Statistics do
  @moduledoc """
  How one habit is really going.
  """
  use LiripipWeb, :live_view

  alias Liripip.Habits
  alias LiripipWeb.HabitLive.Format

  # How many more gaps each "Show older" adds
  @step 20
  # How often to check whether a new day has started where the user is
  @day_check_ms :timer.minutes(1)

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <.header>
        <span class="wrap-anywhere">{@habit.name}</span>
        <:subtitle>Statistics</:subtitle>
      </.header>

      <p :if={@habit.archived_at} id="archived-note">This habit is archived.</p>
      <p :if={!@habit.archived_at && @habit.urgency.days_left < 0} id="overdue-note">
        Right now it is {Format.time_left(@habit.urgency)}.
      </p>

      <p :if={@summary.total == 0} id="not-enough-history" class="text-xl">
        Not enough history yet. {Format.interval(@habit)} is the plan, and how it really goes shows
        after doing it {if(@gaps == [], do: "a second time", else: "again")}.
      </p>

      <dl :if={@summary.total > 0} id="summary" class="grid gap-x-8 gap-y-4 sm:grid-cols-2">
        <div>
          <dt>{Format.interval(@habit)}. You do it about</dt>
          <dd id="average" class="text-2xl font-bold">
            {Format.average(@summary.average_days, Format.unit(@habit))}
          </dd>
        </div>
        <div>
          <dt>On time</dt>
          <dd id="on-time" class="text-2xl font-bold">{@summary.on_time} of {@summary.total}</dd>
        </div>
      </dl>

      <section :if={@gaps != []} aria-labelledby="gaps-title" class="pt-4">
        <h2 id="gaps-title" class="text-xl font-bold">Time between completions</h2>
        <p :if={@summary.total > 0} class="gap-key">
          <span class="gap-swatch"></span>
          On time <span class="gap-swatch is-late"></span>
          Late <span class="gap-due-key"></span>
          When it was due
        </p>
        <table id="gaps" class="gaps">
          <thead class="sr-only">
            <tr>
              <th scope="col">Done on</th>
              <th scope="col">Days since the time before</th>
              <th scope="col">Result</th>
            </tr>
          </thead>
          <tbody>
            <tr :for={gap <- Enum.take(@gaps, @limit)} :key={gap.to} id={"gap-#{gap.to}"}>
              <th scope="row">{Format.date(gap.to)}</th>
              <td>
                <span class="gap-days">{Format.days(gap.days)}</span>
                <span class="gap-track" aria-hidden="true">
                  <span
                    class={["gap-bar", gap.archived? && "is-archived", gap.days_late > 0 && "is-late"]}
                    style={"width: #{share(gap.days, @longest)}%"}
                  >
                  </span>
                  <span
                    :if={!gap.archived?}
                    class="gap-due"
                    style={"left: #{share(gap.due_after, @longest)}%"}
                  >
                  </span>
                </span>
              </td>
              <td>{result(gap)}</td>
            </tr>
            <tr :if={length(@gaps) <= @limit}>
              <th scope="row">{Format.date(@first_completed_on)}</th>
              <td colspan="2">First time</td>
            </tr>
          </tbody>
        </table>
        <button
          :if={length(@gaps) > @limit}
          id="show-older"
          type="button"
          class="cursor-pointer underline"
          phx-click="show_older"
        >
          Show older
        </button>
      </section>

      <p :if={@gaps != []} id="explanation" class="text-base">
        Each completion is compared with the interval or schedule that was set on that day. Gaps that include
        time in the archive don't count. Neither is known from before Liripip had statistics, so older
        completions are compared with the oldest one it knows.
      </p>

      <p class="flex gap-5">
        <.link navigate={~p"/"} class="underline">Back to your habits</.link>
        <.link navigate={~p"/statistics"} class="underline">All statistics</.link>
      </p>
    </Layouts.app>
    """
  end

  defp share(days, longest), do: Float.round(days / longest * 100, 2)

  defp result(%{archived?: true}), do: "Archived"
  defp result(%{days_late: 0}), do: "On time"
  defp result(%{days_late: days}), do: "#{Format.days(days)} late"

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    if connected?(socket) do
      Habits.subscribe(socket.assigns.current_scope)
      :timer.send_interval(@day_check_ms, :check_day)
    end

    {:ok, socket |> assign(id: id, limit: @step) |> load()}
  end

  @impl true
  def handle_event("show_older", _params, socket),
    do: {:noreply, socket |> update(:limit, &(&1 + @step)) |> assign_longest()}

  @impl true
  def handle_info(:habits_changed, socket), do: {:noreply, load(socket)}

  def handle_info(:check_day, socket) do
    if Habits.today(socket.assigns.current_scope) == socket.assigns.today,
      do: {:noreply, socket},
      else: {:noreply, load(socket)}
  end

  defp load(socket) do
    scope = socket.assigns.current_scope

    today = Habits.today(scope)

    if statistics = Habits.get_statistics(scope, socket.assigns.id, today) do
      socket
      |> assign(statistics)
      |> assign(today: today)
      |> assign(page_title: "Statistics of #{statistics.habit.name}")
      |> assign_longest()
    else
      socket
      |> put_flash(:error, "There are no statistics for this.")
      |> push_navigate(to: ~p"/")
    end
  end

  # The longest bar fills the width. The due dates have to fit as well.
  defp assign_longest(socket) do
    longest =
      socket.assigns.gaps
      |> Enum.take(socket.assigns.limit)
      |> Enum.map(&if(&1.archived?, do: &1.days, else: max(&1.days, &1.due_after)))
      |> Enum.max(fn -> 1 end)

    assign(socket, longest: longest)
  end
end
