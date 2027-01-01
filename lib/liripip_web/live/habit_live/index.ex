defmodule LiripipWeb.HabitLive.Index do
  use LiripipWeb, :live_view

  import LiripipWeb.HabitLive.Components

  alias Liripip.Habits
  alias LiripipWeb.HabitLive.Format

  # How often to check whether a new day has started where the user is
  @day_check_ms :timer.minutes(1)
  @undo_ms :timer.seconds(10)
  # How many more completions each "Show older" adds to the history
  @history_step 20
  # How many more icons each "Show more" adds
  @icon_step 64
  # A starting point, so that only the name has to be filled in
  @new_habit %{"interval_count" => "1", "interval_unit" => "month", "schedule" => "monthly"}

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

      <%!-- No recovery: a page that reconnects could undo a choice from another device --%>
      <.form
        :if={match?([_, _ | _], @habits)}
        for={@sort_form}
        id="sort-form"
        class="sort-form"
        phx-change="sort"
        phx-submit="sort"
        phx-auto-recover="ignore"
        phx-hook=".SortForm"
        data-sort={@sort_form[:sort].value}
      >
        <.input
          field={@sort_form[:sort]}
          type="select"
          label="Sort by"
          options={[Urgency: :urgency, "Due date": :due_date, Name: :name, "Last done": :last_done]}
          class="select w-auto"
        />
      </.form>
      <script :type={Phoenix.LiveView.ColocatedHook} name=".SortForm">
        // LiveView leaves a focused menu alone, so it would keep showing the old
        // order after another tab or device changed it. A choice made without a
        // connection is lost, and the menu must not look as if it was saved.
        export default {
          mounted() { this.showSaved() },
          reconnected() { this.showSaved() },
          updated() { this.showSaved() },
          showSaved() {
            this.el.querySelector("select").value = this.el.dataset.sort
          }
        }
      </script>

      <div :if={@habits != []} id="habits" class="habits" phx-hook=".Tiles">
        <section
          :for={{group, habits} <- @sections}
          :key={group && group.id}
          id={section_id(group)}
          aria-labelledby={"#{section_id(group)}-name"}
        >
          <%!-- Without groups in use there is nothing to tell apart --%>
          <h2
            id={"#{section_id(group)}-name"}
            class={if(match?([{nil, _}], @sections), do: "sr-only", else: "section-name")}
          >
            {if(group, do: group.name, else: "Ungrouped")}
          </h2>
          <ul class="tiles">
            <.tile_slot
              :for={habit <- habits}
              :key={habit.id}
              habit={habit}
              pinned={habit.id == @pinned_id}
              completion_form={habit.id == @pinned_id && @completion_form}
              history={if(habit.id == @pinned_id, do: @history)}
              today={@today}
            />
          </ul>
        </section>
      </div>

      <script :type={Phoenix.LiveView.ColocatedHook} name=".Tiles">
        // A tile that only moves isn't updated itself, so its open details need
        // to be told. Other updates must not reach them: see keepInView.
        export default {
          mounted() { this.order = this.currentOrder() },
          updated() {
            const order = this.currentOrder()
            if (order === this.order) return
            this.order = order
            this.el.querySelector(".is-pinned")?.dispatchEvent(new Event("tile:moved"))
          },
          currentOrder() {
            return Array.from(this.el.querySelectorAll("section, .tile-slot"), (el) => el.id).join()
          }
        }
      </script>

      <p
        :if={@habits != [] or @groups != [] or @any_done? or @any_archived?}
        class="mt-6 flex flex-wrap gap-x-5"
      >
        <.link
          :if={@habits != [] or @any_archived?}
          id="statistics-link"
          navigate={~p"/statistics"}
          class="underline"
        >
          Statistics
        </.link>
        <.link :if={@groups != []} id="groups-link" navigate={~p"/groups"} class="underline">
          Groups
        </.link>
        <.link :if={@any_done?} id="done-link" navigate={~p"/habits/done"} class="underline">
          Done
        </.link>
        <.link
          :if={@any_archived?}
          id="archived-link"
          navigate={~p"/habits/archived"}
          class="underline"
        >
          Archived habits
        </.link>
      </p>

      <.undo_toast undo={@undo} />

      <.dialog :if={@live_action == :new} id="habit-dialog" title="Add a habit" close={~p"/"}>
        <.form for={@form} id="habit-form" phx-change="validate" phx-submit="save">
          <.kind_field field={@form[:kind]} new?={true} />
          <.habit_fields
            form={@form}
            groups={@groups}
            new_group?={@new_group?}
            icons={@icons}
            today={@today}
          />
          <.input
            :if={kind(@form) == "interval"}
            field={@form[:last_completed_on]}
            type="date"
            label="When did you last do it?"
            max={@today}
            required
          />
          <.button variant="primary" phx-disable-with="Adding...">
            {if(kind(@form) == "once", do: "Add item", else: "Add habit")}
          </.button>
        </.form>
      </.dialog>

      <.dialog
        :if={@live_action == :edit}
        id="habit-dialog"
        title={if(@habit.kind == :once, do: "Edit item", else: "Edit habit")}
        close={~p"/"}
      >
        <.form for={@form} id="habit-form" phx-change="validate" phx-submit="save">
          <.kind_field :if={@habit.kind != :once} field={@form[:kind]} new?={false} />
          <.habit_fields
            form={@form}
            groups={@groups}
            new_group?={@new_group?}
            icons={@icons}
            today={@today}
          />
          <.input
            :if={kind(@form) == "interval" and is_nil(@habit.last_completed_on)}
            field={@form[:last_completed_on]}
            type="date"
            label="When did you last do it?"
            max={@today}
            required
          />
          <.button variant="primary" phx-disable-with="Saving...">Save changes</.button>
        </.form>
      </.dialog>

      <form :if={@icons} id="icon-search" phx-change="search_icons" phx-submit="search_icons"></form>
    </Layouts.app>
    """
  end

  defp section_id(nil), do: "ungrouped"
  defp section_id(group), do: "group-#{group.id}"

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket) do
      Habits.subscribe(socket.assigns.current_scope)
      :timer.send_interval(@day_check_ms, :check_day)
    end

    {:ok,
     socket
     |> assign(page_title: "Your habits", pinned_id: nil, completion_form: nil, undo: nil)
     |> assign(history: nil, history_limit: @history_step, new_group?: false, icons: nil)
     |> load_habits()}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    socket = assign(socket, new_group?: false, icons: nil)
    {:noreply, apply_action(socket, socket.assigns.live_action, params)}
  end

  defp apply_action(socket, :index, _params), do: assign(socket, form: nil, habit: nil)

  defp apply_action(socket, :edit, %{"id" => id}) do
    scope = socket.assigns.current_scope

    if habit = Habits.get_habit(scope, id, socket.assigns.today) do
      form = scope |> Habits.change_habit(habit) |> to_form()
      assign(socket, form: form, habit: habit, pinned_id: nil)
    else
      # The browser's Back button leads here after a habit was edited and then
      # archived or finished
      socket |> put_not_found() |> push_patch(to: ~p"/")
    end
  end

  defp apply_action(socket, :new, _params) do
    changeset = Habits.change_new_habit(socket.assigns.current_scope, @new_habit)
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

      {:noreply, assign(socket, pinned_id: id, completion_form: to_form(changeset), history: nil)}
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

  def handle_event("toggle_history", _params, %{assigns: %{history: nil}} = socket),
    do: {:noreply, load_history(socket, @history_step)}

  def handle_event("toggle_history", _params, socket),
    do: {:noreply, assign(socket, history: nil)}

  def handle_event("show_older", _params, socket),
    do: {:noreply, load_history(socket, socket.assigns.history_limit + @history_step)}

  # The details stay open, since there may be more to correct
  def handle_event("remove_completion", %{"id" => id}, socket) do
    with {:ok, %{completed_on: date} = completion} <-
           Habits.delete_completion(socket.assigns.current_scope, id),
         %{} = habit <- Enum.find(socket.assigns.habits, &(&1.id == completion.habit_id)) do
      {:noreply,
       socket
       |> clear_flash()
       |> offer_undo("Removed #{Format.date(date)}: #{habit.name}", {:removed, completion})}
    else
      {:error, :archived} -> {:noreply, put_not_found(socket)}
      # Another tab removed it or its siblings, and the history will catch up
      _ -> {:noreply, socket}
    end
  end

  def handle_event("delete", %{"id" => id}, socket) do
    if habit = Enum.find(socket.assigns.habits, &(&1.id == id)),
      do: {:ok, _} = Habits.delete_habit(socket.assigns.current_scope, habit)

    # An undo offer may belong to the habit that is now gone
    {:noreply, assign(socket, pinned_id: nil, undo: nil)}
  end

  def handle_event("archive", %{"id" => id}, socket) do
    with %{} = habit <- Enum.find(socket.assigns.habits, &(&1.id == id)),
         {:ok, habit} <- Habits.archive_habit(socket.assigns.current_scope, habit) do
      {:noreply,
       socket
       |> clear_flash()
       |> assign(pinned_id: nil)
       |> offer_undo("Archived: #{habit.name}", {:archived, habit})}
    else
      _ -> {:noreply, put_not_found(socket)}
    end
  end

  # The page is updated by the :habits_changed message that follows
  def handle_event("sort", params, socket) do
    {:ok, _sort} = Habits.put_sort(socket.assigns.current_scope, params["sort"])
    {:noreply, socket}
  end

  def handle_event("undo", _params, %{assigns: %{undo: nil}} = socket), do: {:noreply, socket}

  def handle_event("undo", _params, socket) do
    result = revert(socket.assigns.undo.change, socket.assigns.current_scope)
    socket = socket |> clear_flash() |> assign(undo: nil)

    case result do
      {:ok, _} -> {:noreply, socket}
      {:error, _} -> {:noreply, put_flash(socket, :error, "This can't be undone anymore.")}
    end
  end

  def handle_event("validate", %{"habit" => params}, socket) do
    scope = socket.assigns.current_scope
    {new_group?, params} = group_params(params)

    habit = socket.assigns.habit
    # Fields of a kind that was just chosen aren't in the form yet
    params = habit |> starting_point() |> Map.merge(params)

    changeset =
      if habit,
        do: Habits.change_habit(scope, habit, params),
        else: Habits.change_new_habit(scope, params)

    {:noreply,
     assign(socket, form: to_form(changeset, action: :validate), new_group?: new_group?)}
  end

  def handle_event("toggle_icons", _params, %{assigns: %{icons: nil}} = socket),
    do: {:noreply, load_icons(socket, "", @icon_step)}

  def handle_event("toggle_icons", _params, socket), do: {:noreply, assign(socket, icons: nil)}

  # Late, or repeated by a page that reconnects
  def handle_event(event, _params, %{assigns: %{icons: nil}} = socket)
      when event in ["search_icons", "more_icons"],
      do: {:noreply, socket}

  def handle_event("search_icons", %{"query" => query}, socket),
    do: {:noreply, load_icons(socket, query, @icon_step)}

  def handle_event("more_icons", _params, %{assigns: %{icons: icons}} = socket),
    do: {:noreply, load_icons(socket, icons.query, length(icons.names) + @icon_step)}

  def handle_event("save", %{"habit" => params}, socket) do
    scope = socket.assigns.current_scope
    {new_group?, params} = group_params(params)
    # Pressing Enter right after choosing it can be faster than the name field
    params = if new_group?, do: Map.put_new(params, "new_group_name", ""), else: params

    result =
      case socket.assigns.habit do
        nil -> Habits.create_habit(scope, params)
        habit -> Habits.update_habit(scope, habit, params)
      end

    case result do
      {:ok, _habit} ->
        {:noreply, push_patch(socket, to: ~p"/")}

      {:error, :not_found} ->
        {:noreply, socket |> put_not_found() |> push_patch(to: ~p"/")}

      {:error, changeset} ->
        {:noreply, assign(socket, form: to_form(changeset), new_group?: new_group?)}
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

  defp starting_point(nil), do: @new_habit

  # Going back to the kind it had shows what was saved
  defp starting_point(habit),
    do:
      Map.reject(@new_habit, fn {field, _} -> Map.get(habit, String.to_existing_atom(field)) end)

  # The menu of groups has an extra choice that isn't a group yet
  defp group_params(%{"group_id" => "new"} = params), do: {true, Map.delete(params, "group_id")}
  defp group_params(params), do: {false, Map.delete(params, "new_group_name")}

  # The tile is updated by the :habits_changed message that follows
  defp complete(socket, habit) do
    case Habits.complete_habit(socket.assigns.current_scope, habit) do
      {:ok, completion} ->
        socket
        |> clear_flash()
        |> assign(pinned_id: nil)
        |> offer_undo("Done today: #{habit.name}", {:completed, completion})

      {:error, :not_found} ->
        put_not_found(socket)

      {:error, :already_done} ->
        put_already_done(socket, habit)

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

      {:error, :not_found} ->
        put_not_found(socket)

      {:error, :already_done} ->
        put_already_done(socket, habit)

      {:error, changeset} ->
        assign(socket, completion_form: to_form(changeset))
    end
  end

  # The page catches up by itself, but this may arrive first
  defp put_not_found(socket) do
    socket
    |> clear_flash()
    |> assign(pinned_id: nil)
    |> put_flash(:error, "This is no longer among your habits.")
  end

  defp put_already_done(socket, habit) do
    socket
    |> clear_flash()
    |> assign(pinned_id: nil)
    |> put_flash(:info, "#{habit.name} is already done.")
  end

  # Without this explanation, a tile that doesn't change would look broken
  defp backdated_message(habit, date) do
    if habit.last_completed_on && Date.before?(date, habit.last_completed_on),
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

  defp revert({:completed, completion}, scope) do
    # Another tab may have removed it already
    with {:error, :not_found} <- Habits.undo_complete_habit(scope, completion),
         do: {:ok, completion}
  end

  defp revert({:removed, completion}, scope),
    do: Habits.undo_delete_completion(scope, completion)

  defp revert({:archived, habit}, scope), do: Habits.undo_archive_habit(scope, habit)

  defp load_habits(socket) do
    scope = socket.assigns.current_scope
    today = Habits.today(scope)
    sort = Habits.get_sort(scope)
    groups = Habits.list_groups(scope)
    habits = Habits.list_habits(scope, today, sort)

    socket =
      assign(socket,
        today: today,
        groups: groups,
        habits: habits,
        sections: Habits.divide_by_group(habits, groups),
        sort_form: to_form(%{"sort" => sort}, id: "sort"),
        any_done?: Habits.any_done?(scope),
        any_archived?: Habits.any_archived?(scope)
      )

    if socket.assigns.history,
      do: load_history(socket, socket.assigns.history_limit),
      else: socket
  end

  defp load_icons(socket, query, limit) do
    {names, rest} = query |> Habits.Icon.search() |> Enum.split(limit)
    assign(socket, icons: %{query: query, names: names, more?: rest != []})
  end

  defp load_history(socket, limit) do
    # Not found when it was deleted in another tab a moment ago
    history =
      if habit = Enum.find(socket.assigns.habits, &(&1.id == socket.assigns.pinned_id)) do
        {completions, older?} =
          Habits.list_completions(socket.assigns.current_scope, habit, limit)

        %{completions: completions, older?: older?}
      end

    assign(socket, history: history, history_limit: limit)
  end
end
