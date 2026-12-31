defmodule LiripipWeb.HabitLive.Index do
  use LiripipWeb, :live_view

  import LiripipWeb.HabitLive.Components

  alias Liripip.Habits
  alias LiripipWeb.HabitLive.Format

  # How often to check whether a new day has started where the user is
  @day_check_ms :timer.minutes(1)
  @undo_ms :timer.seconds(10)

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
          completion_form={habit.id == @pinned_id && @completion_form}
          today={@today}
        />
      </ul>

      <.undo_toast undo={@undo} />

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

      <.dialog :if={@live_action == :edit} id="habit-dialog" title="Edit habit" close={~p"/"}>
        <.form for={@form} id="habit-form" phx-change="validate" phx-submit="save">
          <.habit_fields form={@form} />
          <.button variant="primary" phx-disable-with="Saving...">Save changes</.button>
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

    {:ok,
     socket
     |> assign(page_title: "Your habits", pinned_id: nil, completion_form: nil, undo: nil)
     |> load_habits()}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    {:noreply, apply_action(socket, socket.assigns.live_action, params)}
  end

  defp apply_action(socket, :index, _params), do: assign(socket, form: nil, habit: nil)

  defp apply_action(socket, :edit, %{"id" => id}) do
    scope = socket.assigns.current_scope
    habit = Habits.get_habit!(scope, id, socket.assigns.today)
    form = scope |> Habits.change_habit(habit) |> to_form()
    assign(socket, form: form, habit: habit, pinned_id: nil)
  end

  defp apply_action(socket, :new, _params) do
    # A starting point, so that only the name has to be filled in
    params = %{"interval_count" => "1", "interval_unit" => "month"}
    changeset = Habits.change_new_habit(socket.assigns.current_scope, params)
    assign(socket, form: to_form(changeset), habit: nil, pinned_id: nil)
  end

  @impl true
  def handle_event("pin", %{"id" => id}, socket) do
    # The second half of a double click, or a click on a tile that is open
    # already, must not empty the form
    if socket.assigns.pinned_id == id do
      {:noreply, socket}
    else
      changeset = Habits.change_completion(socket.assigns.current_scope)
      {:noreply, assign(socket, pinned_id: id, completion_form: to_form(changeset))}
    end
  end

  # Names the habit because clicking from one tile to another sends both an
  # unpin and a pin, in no guaranteed order.
  def handle_event("unpin", %{"id" => id}, socket) do
    if socket.assigns.pinned_id == id,
      do: {:noreply, assign(socket, pinned_id: nil)},
      else: {:noreply, socket}
  end

  def handle_event("complete", %{"id" => id}, socket) do
    # Not found when it was deleted in another tab a moment ago
    if habit = Enum.find(socket.assigns.habits, &(&1.id == id)),
      do: {:noreply, complete(socket, habit)},
      else: {:noreply, socket}
  end

  def handle_event("backdate", %{"completion" => params}, socket) do
    if habit = Enum.find(socket.assigns.habits, &(&1.id == socket.assigns.pinned_id)),
      do: {:noreply, backdate(socket, habit, params)},
      else: {:noreply, socket}
  end

  def handle_event("delete", %{"id" => id}, socket) do
    if habit = Enum.find(socket.assigns.habits, &(&1.id == id)),
      do: {:ok, _} = Habits.delete_habit(socket.assigns.current_scope, habit)

    # An undo offer may belong to the habit that is now gone
    {:noreply, assign(socket, pinned_id: nil, undo: nil)}
  end

  def handle_event("undo", _params, %{assigns: %{undo: nil}} = socket), do: {:noreply, socket}

  def handle_event("undo", _params, socket) do
    revert(socket.assigns.undo.change, socket.assigns.current_scope)
    {:noreply, assign(socket, undo: nil)}
  end

  def handle_event("validate", %{"habit" => params}, socket) do
    scope = socket.assigns.current_scope

    changeset =
      case socket.assigns.habit do
        nil -> Habits.change_new_habit(scope, params)
        habit -> Habits.change_habit(scope, habit, params)
      end

    {:noreply, assign(socket, form: to_form(changeset, action: :validate))}
  end

  def handle_event("save", %{"habit" => params}, socket) do
    scope = socket.assigns.current_scope

    result =
      case socket.assigns.habit do
        nil -> Habits.create_habit(scope, params)
        habit -> Habits.update_habit(scope, habit, params)
      end

    case result do
      {:ok, _habit} -> {:noreply, push_patch(socket, to: ~p"/")}
      {:error, changeset} -> {:noreply, assign(socket, form: to_form(changeset))}
    end
  end

  @impl true
  def handle_info(:habits_changed, socket), do: {:noreply, load_habits(socket)}

  # Leaves a newer offer alone
  def handle_info({:expire_undo, ref}, socket) do
    case socket.assigns.undo do
      %{ref: ^ref} -> {:noreply, assign(socket, undo: nil)}
      _ -> {:noreply, socket}
    end
  end

  def handle_info(:check_day, socket) do
    if Habits.today(socket.assigns.current_scope) == socket.assigns.today,
      do: {:noreply, socket},
      else: {:noreply, load_habits(socket)}
  end

  # The tile is updated by the :habits_changed message that follows
  defp complete(socket, habit) do
    case Habits.complete_habit(socket.assigns.current_scope, habit) do
      {:ok, completion} ->
        socket
        |> clear_flash()
        |> assign(pinned_id: nil)
        |> offer_undo("Done today: #{habit.name}", {:completed, completion})

      {:error, _already_recorded} ->
        socket
        |> assign(pinned_id: nil)
        |> put_flash(:info, "Today is already recorded for #{habit.name}.")
    end
  end

  defp backdate(socket, habit, params) do
    case Habits.complete_habit(socket.assigns.current_scope, habit, params) do
      {:ok, completion} ->
        socket
        |> clear_flash()
        |> assign(pinned_id: nil)
        |> offer_undo(
          backdated_message(habit, completion.completed_on),
          {:completed, completion}
        )

      {:error, changeset} ->
        assign(socket, completion_form: to_form(changeset))
    end
  end

  # Without this explanation, a tile that doesn't change would look broken
  defp backdated_message(habit, date) do
    if Date.before?(date, habit.last_completed_on),
      do:
        "Added #{Format.date(date)}. #{habit.name} was last done later, " <>
          "on #{Format.date(habit.last_completed_on)}.",
      else: "Done on #{Format.date(date)}: #{habit.name}"
  end

  defp offer_undo(socket, message, change) do
    ref = make_ref()
    Process.send_after(self(), {:expire_undo, ref}, @undo_ms)
    assign(socket, undo: %{ref: ref, message: message, change: change})
  end

  # Fails harmlessly if another tab already did the same
  defp revert({:completed, completion}, scope), do: Habits.delete_completion(scope, completion.id)

  defp load_habits(socket) do
    scope = socket.assigns.current_scope
    today = Habits.today(scope)
    assign(socket, today: today, habits: Habits.list_habits(scope, today))
  end
end
