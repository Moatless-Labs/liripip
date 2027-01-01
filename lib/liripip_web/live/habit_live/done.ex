defmodule LiripipWeb.HabitLive.Done do
  @moduledoc """
  One-off items that are finished, with a way to reopen them.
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
        Done
        <:subtitle>Things you only had to do once.</:subtitle>
      </.header>

      <p :if={@items == []} id="no-done-items">
        Nothing here yet. Add something that is due once, and it moves here when you have done it.
      </p>

      <ul :if={@items != []} id="done-items" class="divide-y divide-base-300">
        <li
          :for={item <- @items}
          :key={item.id}
          id={"done-#{item.id}"}
          class="flex flex-wrap items-center gap-x-5 gap-y-1 py-3"
        >
          <div class="min-w-48 flex-1">
            <h2 class="text-xl font-bold leading-tight wrap-anywhere" phx-no-format><.habit_icon name={item.icon} />{item.name}</h2>
            <p>Done {Format.date(item.last_completed_on)}, due {Format.date(item.due_on)}</p>
          </div>
          <div class="flex items-center gap-5">
            <.button
              phx-click={JS.push("reopen", value: %{id: item.id})}
              aria-label={"Reopen #{item.name}"}
            >
              Reopen
            </.button>
            <button
              type="button"
              class="cursor-pointer text-error underline"
              phx-click={JS.push("delete", value: %{id: item.id})}
              aria-label={"Delete #{item.name}"}
              data-confirm={Format.confirm_delete(item)}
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
    {:ok, socket |> assign(page_title: "Done") |> load_items()}
  end

  # The list is updated by the :habits_changed message that follows
  @impl true
  def handle_event("reopen", %{"id" => id}, socket) do
    with %{} = item <- find(socket, id),
         {:ok, _} <- Habits.reopen_habit(socket.assigns.current_scope, item) do
      {:noreply, show(socket, :info, "#{item.name} is back with your habits.")}
    else
      _ -> {:noreply, show(socket, :error, "This was reopened, archived or deleted.")}
    end
  end

  def handle_event("delete", %{"id" => id}, socket) do
    if item = find(socket, id) do
      {:ok, _} = Habits.delete_habit(socket.assigns.current_scope, item)
      {:noreply, show(socket, :info, "Deleted #{item.name}.")}
    else
      {:noreply, socket}
    end
  end

  @impl true
  def handle_info(:habits_changed, socket), do: {:noreply, load_items(socket)}

  defp find(socket, id), do: Enum.find(socket.assigns.items, &(&1.id == id))
  defp show(socket, kind, message), do: socket |> clear_flash() |> put_flash(kind, message)

  defp load_items(socket),
    do: assign(socket, items: Habits.list_done_habits(socket.assigns.current_scope))
end
