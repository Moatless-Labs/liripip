defmodule LiripipWeb.HabitLive.Archived do
  @moduledoc """
  The habits that were put away, with a way to bring them back.
  """
  use LiripipWeb, :live_view

  import LiripipWeb.HabitLive.Components, only: [habit_icon: 1]

  alias Liripip.Habits
  alias LiripipWeb.HabitLive.Format

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <.header>
        Archived habits
        <:subtitle>They keep their history and come back as if they had never been away.</:subtitle>
      </.header>

      <p :if={@habits == []} id="no-archived-habits">
        Nothing is archived. To put a habit away, click its tile and choose Archive.
      </p>

      <ul :if={@habits != []} id="archived-habits" class="divide-y divide-base-300">
        <li
          :for={habit <- @habits}
          :key={habit.id}
          id={"archived-#{habit.id}"}
          class="flex flex-wrap items-center gap-x-5 gap-y-1 py-3"
        >
          <div class="min-w-48 flex-1">
            <h2 class="text-xl font-bold leading-tight wrap-anywhere" phx-no-format><.habit_icon name={habit.icon} />{habit.name}</h2>
            <p>{Format.summary(habit)}</p>
          </div>
          <div class="flex items-center gap-5">
            <.link
              :if={Format.statistics?(habit)}
              navigate={~p"/habits/#{habit}/statistics"}
              class="underline"
              aria-label={"Statistics of #{habit.name}"}
            >
              Statistics
            </.link>
            <.button
              phx-click={JS.push("restore", value: %{id: habit.id})}
              aria-label={"Restore #{habit.name}"}
            >
              Restore
            </.button>
            <button
              type="button"
              class="cursor-pointer text-error underline"
              phx-click={JS.push("delete", value: %{id: habit.id})}
              aria-label={"Delete #{habit.name}"}
              data-confirm={Format.confirm_delete(habit)}
            >
              Delete
            </button>
          </div>
        </li>
      </ul>

      <p><.link navigate={~p"/"} class="underline">Back to your habits</.link></p>
    </Layouts.app>
    """
  end

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: Habits.subscribe(socket.assigns.current_scope)
    {:ok, socket |> assign(page_title: "Archived habits") |> load_habits()}
  end

  # The list is updated by the :habits_changed message that follows
  @impl true
  def handle_event("restore", %{"id" => id}, socket) do
    with %{} = habit <- find(socket, id),
         {:ok, _} <- Habits.restore_habit(socket.assigns.current_scope, habit) do
      {:noreply, show(socket, :info, restored_message(habit))}
    else
      _ -> {:noreply, show(socket, :error, "This habit was restored or deleted.")}
    end
  end

  def handle_event("delete", %{"id" => id}, socket) do
    if habit = find(socket, id) do
      {:ok, _} = Habits.delete_habit(socket.assigns.current_scope, habit)
      {:noreply, show(socket, :info, "Deleted #{habit.name}.")}
    else
      {:noreply, socket}
    end
  end

  @impl true
  def handle_info(:habits_changed, socket), do: {:noreply, load_habits(socket)}

  defp restored_message(%{kind: :once, last_completed_on: %Date{}} = item),
    do: "#{item.name} is back under Done."

  defp restored_message(habit), do: "#{habit.name} is back with your habits."

  defp find(socket, id), do: Enum.find(socket.assigns.habits, &(&1.id == id))
  defp show(socket, kind, message), do: socket |> clear_flash() |> put_flash(kind, message)

  defp load_habits(socket),
    do: assign(socket, habits: Habits.list_archived_habits(socket.assigns.current_scope))
end
