defmodule LiripipWeb.HabitLive.Groups do
  @moduledoc """
  Where people add, rename, reorder and delete their groups.
  """
  use LiripipWeb, :live_view

  alias Liripip.Habits
  alias Liripip.Habits.Group
  alias LiripipWeb.HabitLive.Format

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <.header>
        Groups
        <:subtitle>
          Your habits are shown in this order. Groups without active habits are hidden there.
        </:subtitle>
      </.header>

      <p :if={@groups == []} id="no-groups">
        You have no groups yet. Add one here, or while adding or editing a habit.
      </p>

      <ol :if={@groups != []} id="groups" class="divide-y divide-base-300" phx-hook=".Groups">
        <li
          :for={{group, index} <- Enum.with_index(@groups, 1)}
          :key={group.id}
          id={"group-#{group.id}"}
          class="py-3"
        >
          <div class="flex flex-wrap items-center gap-x-5 gap-y-1">
            <div class="min-w-48 flex-1">
              <h2 class="text-xl font-bold leading-tight wrap-anywhere">{group.name}</h2>
              <p>{Format.habit_count(group)}</p>
            </div>
            <div class="flex items-center gap-4">
              <%!-- Not disabled at the ends, since that would drop the keyboard focus --%>
              <button
                :for={{direction, icon, end?} <- directions(index, length(@groups))}
                type="button"
                id={"move-#{direction}-#{group.id}"}
                class={["p-1", if(end?, do: "opacity-30", else: "cursor-pointer")]}
                phx-click={JS.push("move", value: %{id: group.id, direction: direction})}
                aria-label={"Move #{group.name} #{direction}"}
                aria-disabled={to_string(end?)}
                title={"Move #{direction}"}
              >
                <.icon name={icon} class="size-6" />
              </button>
              <button
                type="button"
                class="cursor-pointer underline"
                phx-click={JS.push("edit", value: %{id: group.id})}
                aria-label={"Rename #{group.name}"}
              >
                Rename
              </button>
              <button
                type="button"
                class="cursor-pointer text-error underline"
                phx-click={JS.push("delete", value: %{id: group.id})}
                aria-label={"Delete #{group.name}"}
                data-confirm={Format.confirm_delete_group(group)}
              >
                Delete
              </button>
            </div>
          </div>
          <.form
            :if={@editing_id == group.id}
            for={@rename_form}
            id="rename-form"
            phx-submit="rename"
            class="mt-2 flex flex-wrap items-end gap-x-3"
          >
            <.input
              field={@rename_form[:name]}
              label="New name"
              autocomplete="off"
              maxlength="50"
              required
              phx-mounted={JS.focus()}
            />
            <div class="mb-3 flex items-center gap-5">
              <.button variant="primary">Save</.button>
              <button type="button" class="cursor-pointer underline" phx-click="cancel">
                Cancel
              </button>
            </div>
          </.form>
        </li>
      </ol>
      <p id="moved" class="sr-only" role="status">{@moved}</p>

      <script :type={Phoenix.LiveView.ColocatedHook} name=".Groups">
        // Moving a group in the page, or closing the form in it, makes the
        // browser drop the focus, and keyboard users would start over
        export default {
          mounted() {
            this.el.addEventListener("focusin", (event) => { this.lastFocused = event.target })
            this.el.addEventListener("focusout", (event) => {
              // Left on purpose, instead of taken away by an update
              if (event.relatedTarget) this.lastFocused = null
            })
          },
          beforeUpdate() {
            this.row = this.lastFocused?.closest("li")
          },
          updated() {
            if (document.activeElement !== document.body || !this.lastFocused) return
            const target = this.lastFocused.isConnected
              ? this.lastFocused
              : this.row?.isConnected && this.row.querySelector("button")
            if (target) target.focus()
          }
        }
      </script>

      <.form
        for={@add_form}
        id="add-form"
        phx-submit="add"
        class="flex flex-wrap items-end gap-x-3"
      >
        <.input
          field={@add_form[:name]}
          label="Add a group"
          placeholder="Kitchen"
          autocomplete="off"
          maxlength="50"
          required
          phx-mounted={@added > 0 && JS.focus()}
        />
        <.button class="btn btn-primary btn-soft mb-3">Add</.button>
      </.form>

      <p><.link navigate={~p"/"} class="underline">Back to your habits</.link></p>
    </Layouts.app>
    """
  end

  defp directions(index, count),
    do: [
      {"up", "hero-chevron-up", index == 1},
      {"down", "hero-chevron-down", index == count}
    ]

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: Habits.subscribe(socket.assigns.current_scope)

    {:ok,
     socket
     |> assign(page_title: "Groups", editing_id: nil, rename_form: nil, moved: nil, added: 0)
     |> assign_add_form()
     |> load_groups()}
  end

  # The list is updated by the :habits_changed message that follows
  @impl true
  def handle_event("add", %{"group" => params}, socket) do
    case Habits.create_group(socket.assigns.current_scope, params) do
      {:ok, _group} ->
        {:noreply, socket |> clear_flash() |> update(:added, &(&1 + 1)) |> assign_add_form()}

      {:error, changeset} ->
        {:noreply, assign(socket, add_form: to_add_form(changeset, socket.assigns.added))}
    end
  end

  def handle_event("move", %{"id" => id, "direction" => direction}, socket)
      when direction in ["up", "down"] do
    direction = if direction == "up", do: :up, else: :down

    with %{} = group <- find(socket, id),
         {:ok, place} <- Habits.move_group(socket.assigns.current_scope, group, direction) do
      count = length(socket.assigns.groups)
      {:noreply, assign(socket, moved: "#{group.name} is now number #{place} of #{count}.")}
    else
      _ -> {:noreply, put_not_found(socket)}
    end
  end

  def handle_event("edit", %{"id" => id}, socket) do
    if group = find(socket, id) do
      changeset = Habits.change_group(socket.assigns.current_scope, group)
      {:noreply, assign(socket, editing_id: id, rename_form: to_rename_form(changeset))}
    else
      {:noreply, put_not_found(socket)}
    end
  end

  def handle_event("cancel", _params, socket), do: {:noreply, assign(socket, editing_id: nil)}

  def handle_event("rename", %{"group" => params}, socket) do
    if group = find(socket, socket.assigns.editing_id) do
      case Habits.rename_group(socket.assigns.current_scope, group, params) do
        {:ok, _group} -> {:noreply, socket |> clear_flash() |> assign(editing_id: nil)}
        {:error, changeset} -> {:noreply, assign(socket, rename_form: to_rename_form(changeset))}
      end
    else
      {:noreply, put_not_found(socket)}
    end
  end

  def handle_event("delete", %{"id" => id}, socket) do
    if group = find(socket, id) do
      {:ok, _} = Habits.delete_group(socket.assigns.current_scope, group)
      {:noreply, socket |> clear_flash() |> put_flash(:info, "Deleted #{group.name}.")}
    else
      {:noreply, socket}
    end
  end

  @impl true
  def handle_info(:habits_changed, socket), do: {:noreply, load_groups(socket)}

  defp find(socket, id), do: Enum.find(socket.assigns.groups, &(&1.id == id))

  defp put_not_found(socket) do
    socket
    |> clear_flash()
    |> assign(editing_id: nil)
    |> put_flash(:error, "This group was deleted.")
  end

  defp assign_add_form(socket) do
    scope = socket.assigns.current_scope
    changeset = Habits.change_group(scope, %Group{user_id: scope.user.id})
    assign(socket, add_form: to_add_form(changeset, socket.assigns.added))
  end

  # Browsers keep what was typed in a field that has focus. A new id for each
  # added group gives an empty field, which then takes the focus.
  defp to_add_form(changeset, added), do: to_form(changeset, id: "new-group-#{added}")
  defp to_rename_form(changeset), do: to_form(changeset, id: "rename-group")

  defp load_groups(socket),
    do: assign(socket, groups: Habits.list_groups(socket.assigns.current_scope))
end
