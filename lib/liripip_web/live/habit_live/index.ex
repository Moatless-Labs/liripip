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
      <:actions>
        <.button id="new-habit" patch={~p"/habits/new"} variant="primary">Add a habit</.button>
      </:actions>

      <h1 class="sr-only">Your habits</h1>

      <div :if={@habits == []} id="no-habits" class="mx-auto max-w-md pt-16 text-xl">
        <p class="text-2xl font-bold">Nothing to keep up with yet</p>
        <p class="mt-2">
          Add something you want to do every so often, like calling a friend or watering the
          plants. Its tile starts out green and reddens until you do it again.
        </p>
      </div>

      <ul :if={@habits != []} id="habits" class="tiles">
        <.tile_slot
          :for={habit <- @habits}
          :key={habit.id}
          habit={habit}
          pinned={habit.id == @pinned_id}
        />
      </ul>

      <.dialog :if={@live_action == :new} id="habit-dialog" title="Add a habit" close={~p"/"}>
        <.form for={@form} id="habit-form" phx-change="validate" phx-submit="save">
          <.habit_fields form={@form} />
          <.input
            field={@form[:last_completed_on]}
            type="date"
            label="When did you last do it?"
            max={@today}
            required
          />
          <.button variant="primary" phx-disable-with="Adding...">Add habit</.button>
        </.form>
      </.dialog>
    </Layouts.app>
    """
  end

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket) do
      Habits.subscribe(socket.assigns.current_scope)
      :timer.send_interval(@day_check_ms, :check_day)
    end

    {:ok, socket |> assign(page_title: "Your habits", pinned_id: nil) |> load_habits()}
  end

  @impl true
  def handle_params(_params, _uri, socket) do
    {:noreply, apply_action(socket, socket.assigns.live_action)}
  end

  defp apply_action(socket, :index), do: assign(socket, form: nil)

  defp apply_action(socket, :new) do
    # A starting point, so that only the name has to be filled in
    params = %{"interval_count" => "1", "interval_unit" => "month"}
    changeset = Habits.change_new_habit(socket.assigns.current_scope, params)
    assign(socket, form: to_form(changeset))
  end

  @impl true
  def handle_event("pin", %{"id" => id}, socket) do
    {:noreply, assign(socket, pinned_id: id)}
  end

  # Names the habit because clicking from one tile to another sends both an
  # unpin and a pin, in no guaranteed order.
  def handle_event("unpin", %{"id" => id}, socket) do
    if socket.assigns.pinned_id == id,
      do: {:noreply, assign(socket, pinned_id: nil)},
      else: {:noreply, socket}
  end

  def handle_event("validate", %{"habit" => params}, socket) do
    changeset = Habits.change_new_habit(socket.assigns.current_scope, params)
    {:noreply, assign(socket, form: to_form(changeset, action: :validate))}
  end

  def handle_event("save", %{"habit" => params}, socket) do
    case Habits.create_habit(socket.assigns.current_scope, params) do
      {:ok, _habit} -> {:noreply, push_patch(socket, to: ~p"/")}
      {:error, changeset} -> {:noreply, assign(socket, form: to_form(changeset))}
    end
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
