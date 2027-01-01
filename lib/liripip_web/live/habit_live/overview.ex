defmodule LiripipWeb.HabitLive.Overview do
  @moduledoc """
  Statistics across all habits.
  """
  use LiripipWeb, :live_view

  alias Liripip.Habits
  alias LiripipWeb.HabitLive.Format

  # How often to check whether a new day has started where the user is
  @day_check_ms :timer.minutes(1)

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <.header>Statistics</.header>

      <p :if={!@any_repeating?} id="no-statistics" class="text-xl">
        There is nothing to count yet. Add a habit that repeats, and this page shows how it
        goes.
      </p>

      <section :if={@any_repeating?} aria-labelledby="months-title">
        <h2 id="months-title" class="text-xl font-bold">Completions per month</h2>
        <ol id="months" class="months">
          <li :for={{month, count} <- @months} id={"month-#{month}"}>
            <span class="sr-only">{Calendar.strftime(month, "%B %Y")}: {count}</span>
            <span class="month-column" aria-hidden="true">
              <span>{count}</span>
              <span class="month-bar" style={"height: #{count / @busiest * 100}%"}></span>
            </span>
            <span aria-hidden="true">{Calendar.strftime(month, "%b")}</span>
            <span class="month-year" aria-hidden="true">{year(month, @months)}</span>
          </li>
        </ol>
      </section>

      <section :if={@any_repeating?} aria-labelledby="neglected-title" class="pt-6">
        <h2 id="neglected-title" class="text-xl font-bold">Most neglected</h2>
        <p id="neglected-explanation">
          The habits that are late for the largest share of the times they came due. Being overdue
          now counts as late once more. A habit needs at least three times, so that a single slip
          doesn't put it here.
        </p>
        <p :if={@neglected == []} id="none-neglected" class="mt-3 font-bold">
          None so far.
        </p>
        <ol :if={@neglected != []} id="neglected" class="mt-2 divide-y divide-base-300">
          <li
            :for={%{habit: habit, late: late, total: total} <- @neglected}
            id={"neglected-#{habit.id}"}
            class="flex flex-wrap items-baseline justify-between gap-x-5 py-2"
          >
            <.link
              navigate={~p"/habits/#{habit}/statistics"}
              class="text-lg font-bold underline wrap-anywhere"
            >
              {habit.name}
            </.link>
            <span>Late {late} of {Format.times(total)}</span>
          </li>
        </ol>
      </section>

      <p><.link navigate={~p"/"} class="underline">Back to your habits</.link></p>
    </Layouts.app>
    """
  end

  # Below the first month and each January
  defp year(month, [{first, _} | _]),
    do: if(month == first or month.month == 1, do: month.year)

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket) do
      Habits.subscribe(socket.assigns.current_scope)
      :timer.send_interval(@day_check_ms, :check_day)
    end

    {:ok, socket |> assign(page_title: "Statistics") |> load()}
  end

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
    months = Habits.count_completions_by_month(scope, today)

    assign(socket,
      today: today,
      any_repeating?: Habits.any_repeating?(scope),
      months: months,
      busiest: months |> Enum.map(&elem(&1, 1)) |> Enum.max() |> max(1),
      neglected: Habits.list_neglected_habits(scope, today)
    )
  end
end
