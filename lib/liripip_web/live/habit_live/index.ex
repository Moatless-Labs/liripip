defmodule LiripipWeb.HabitLive.Index do
  use LiripipWeb, :live_view

  import LiripipWeb.HabitLive.Components

  alias Liripip.Habits

  # How often to check whether a new day has started where the user is
  @day_check_ms :timer.minutes(1)

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} wide>
      <h1 class="sr-only">Your habits</h1>

      <div :if={@habits == []} id="no-habits" class="mx-auto max-w-md pt-16 text-xl">
        <p class="text-2xl font-bold">Nothing to keep up with yet</p>
        <p class="mt-2">
          Add something you want to do every so often, like calling a friend or watering the
          plants. Its tile starts out green and reddens until you do it again.
        </p>
      </div>

      <ul :if={@habits != []} id="habits" class="tiles">
        <li :for={habit <- @habits} :key={habit.id} id={"habit-#{habit.id}"} class="tile-slot">
          <.tile habit={habit} />
        </li>
      </ul>
    </Layouts.app>
    """
  end

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket) do
      Habits.subscribe(socket.assigns.current_scope)
      :timer.send_interval(@day_check_ms, :check_day)
    end

    {:ok, socket |> assign(:page_title, "Your habits") |> load_habits()}
  end

  @impl true
  def handle_info(:habits_changed, socket), do: {:noreply, load_habits(socket)}

  def handle_info(:check_day, socket) do
    if Habits.today(socket.assigns.current_scope) == socket.assigns.today,
      do: {:noreply, socket},
      else: {:noreply, load_habits(socket)}
  end

  defp load_habits(socket) do
    scope = socket.assigns.current_scope
    today = Habits.today(scope)
    assign(socket, today: today, habits: Habits.list_habits(scope, today))
  end
end
