defmodule LiripipWeb.HabitLive.Components do
  @moduledoc """
  The parts of the habits page.
  """
  use LiripipWeb, :html

  alias Liripip.Habits.Icon
  alias LiripipWeb.HabitLive.{Format, TileColor}
  alias LiripipWeb.Links

  @doc """
  A tile together with its details, which float next to it.

  Hovering previews the details, for as long as the pointer is on the tile or in
  them. Clicking pins them open.
  """
  attr :habit, Liripip.Habits.Habit, required: true
  attr :pinned, :boolean, required: true
  attr :completion_form, :any, required: true, doc: "the form for another day, when pinned"
  attr :history, :map, required: true, doc: "the completions to show, when opened"
  attr :today, Date, required: true

  def tile_slot(assigns) do
    ~H"""
    <li
      id={"habit-#{@habit.id}"}
      data-habit-id={@habit.id}
      class={["tile-slot", @pinned && "is-pinned"]}
      phx-hook=".TileSlot"
      phx-click-away={@pinned && JS.push("unpin", value: %{id: @habit.id})}
    >
      <.tile
        habit={@habit}
        id={"tile-#{@habit.id}"}
        phx-click={JS.push("pin", value: %{id: @habit.id})}
        aria-expanded={to_string(@pinned)}
        aria-controls={"details-#{@habit.id}"}
      />
      <div
        id={"details-#{@habit.id}"}
        class="tile-details"
        role="group"
        aria-label={"Details of #{@habit.name}"}
        phx-window-keydown={
          @pinned &&
            JS.push("unpin", value: %{id: @habit.id}) |> JS.focus(to: "#tile-#{@habit.id}")
        }
        phx-key="Escape"
      >
        <.details habit={@habit} pinned={@pinned} />
        <p :if={!@pinned} class="mt-2">Double-click to mark as done today.</p>
        <div :if={@pinned} class="mt-3">
          <.button phx-click={JS.push("complete", value: %{id: @habit.id})} variant="primary">
            Done today
          </.button>
          <.form
            for={@completion_form}
            id="completion-form"
            phx-submit="backdate"
            class="mt-3 grid grid-cols-[1fr_auto] items-start gap-x-2"
          >
            <label for="completed-on" class="col-span-2">Or done on another day</label>
            <.input
              field={@completion_form[:completed_on]}
              id="completed-on"
              type="date"
              max={@today}
              required
            />
            <.button class="btn mt-1">Record</.button>
          </.form>
          <.history
            :if={@habit.kind != :once}
            history={@history}
            keep_one?={@habit.kind == :interval}
          />
          <div class="mt-2 flex gap-5">
            <.link
              :if={Format.statistics?(@habit)}
              navigate={~p"/habits/#{@habit}/statistics"}
              class="underline"
            >
              Statistics
            </.link>
            <.link patch={~p"/habits/#{@habit}/edit"} class="underline">Edit</.link>
            <button
              type="button"
              class="cursor-pointer underline"
              phx-click={JS.push("archive", value: %{id: @habit.id})}
            >
              Archive
            </button>
            <button
              type="button"
              class="cursor-pointer text-error underline"
              phx-click={JS.push("delete", value: %{id: @habit.id})}
              data-confirm={Format.confirm_delete(@habit)}
            >
              Delete
            </button>
          </div>
        </div>
      </div>
      <script :type={Phoenix.LiveView.ColocatedHook} name=".TileSlot">
        export default {
          mounted() {
            this.details = this.el.querySelector(".tile-details")
            this.place = () => this.placeDetails()
            this.el.addEventListener("mouseenter", this.place)
            this.el.addEventListener("focusin", (event) => {
              this.lastFocused = event.target
              this.place()
            })
            this.el.addEventListener("tile:moved", () => this.updated())
            this.place()

            // LiveView has no binding for double clicks. The two clicks also
            // pin the tile, which completing it undoes.
            this.el.querySelector(".tile").addEventListener("dblclick", () => {
              this.pushEvent("complete", {id: Number(this.el.dataset.habitId)})
            })
          },
          // The server doesn't know these attributes and removes them on updates
          updated() {
            this.place()
            this.keepInView()
          },
          // While pinned, opening the history makes the details taller, and
          // removing a completion can move the tile across the page, which
          // also makes the browser drop the focus. Pinning itself must not
          // scroll, or the second half of a double click would miss the tile.
          keepInView() {
            const pinned = this.el.classList.contains("is-pinned")
            if (pinned && this.wasPinned) {
              this.details.scrollIntoView({block: "nearest"})
              if (document.activeElement === document.body && this.lastFocused?.isConnected) {
                this.lastFocused.focus({preventScroll: true})
              }
            }
            this.wasPinned = pinned
          },
          // Open towards the side of the window that has room
          placeDetails() {
            const tile = this.el.getBoundingClientRect()
            const {offsetWidth: width, offsetHeight: height} = this.details
            const noRoomBelow = tile.bottom + height + 8 > window.innerHeight
            this.el.toggleAttribute("data-open-left", tile.left + width > window.innerWidth)
            this.el.toggleAttribute("data-open-up", noRoomBelow && tile.top > height + 8)
          },
        }
      </script>
    </li>
    """
  end

  attr :history, :map, required: true
  attr :keep_one?, :boolean, required: true, doc: "whether the last one can't be removed"

  defp history(assigns) do
    only_one? = match?(%{completions: [_]}, assigns.history)
    assigns = assign(assigns, locked?: assigns.keep_one? and only_one?)

    ~H"""
    <div class="mt-3">
      <button
        id="history-toggle"
        type="button"
        class="cursor-pointer underline"
        phx-click="toggle_history"
        aria-expanded={to_string(@history != nil)}
        aria-controls="history"
      >
        {if(@history, do: "Hide history", else: "History")}
      </button>
      <div :if={@history} id="history" class="history">
        <ul>
          <li :for={completion <- @history.completions} id={"completion-#{completion.id}"}>
            <span>{Format.date(completion.completed_on)}</span>
            <button
              :if={!@locked?}
              type="button"
              class="cursor-pointer underline"
              aria-label={"Remove #{Format.date(completion.completed_on)}"}
              phx-click={
                JS.push("remove_completion", value: %{id: completion.id})
                |> JS.focus(to: "#history-toggle")
              }
            >
              Remove
            </button>
          </li>
        </ul>
        <button
          :if={@history.older?}
          id="show-older"
          type="button"
          class="cursor-pointer underline"
          phx-click="show_older"
        >
          Show older
        </button>
        <p :if={@history.completions == []} id="no-completions">Not done yet.</p>
        <p :if={@locked?} id="only-completion">
          A habit needs at least one completion. Add the right date first, then remove this one.
        </p>
      </div>
    </div>
    """
  end

  attr :habit, Liripip.Habits.Habit, required: true
  attr :pinned, :boolean, required: true

  defp details(assigns) do
    ~H"""
    <p class="text-xl font-bold leading-tight wrap-anywhere">{@habit.name}</p>
    <.description :if={@habit.description} text={@habit.description} pinned={@pinned} />
    <dl class="mt-2 grid grid-cols-[auto_1fr] gap-x-4">
      <dt>Repeat</dt>
      <dd>{Format.interval(@habit)}</dd>
      <dt>Last done</dt>
      <dd>{Format.last_done(@habit)}</dd>
      <dt>Due</dt>
      <dd>{Format.due(@habit.urgency)}</dd>
    </dl>
    """
  end

  attr :text, :string, required: true
  attr :pinned, :boolean, required: true

  # The keyboard skips links in a preview, which closes when the focus leaves the
  # tile and would take the link with it. Enter opens the details to reach them.
  defp description(assigns) do
    ~H"""
    <p class="habit-description" phx-no-format><%= for part <- Links.split(@text) do %><%= case part do %><% {:text, text} -> %>{text}<% {:link, url} -> %><a href={url} tabindex={!@pinned && "-1"} target="_blank" rel="noopener noreferrer" class="underline">{url}</a><% end %><% end %></p>
    """
  end

  @doc """
  A habit as a colored tile. The tail along the bottom grows with the time
  since the habit was last done, so urgency never depends on color alone.
  """
  attr :habit, Liripip.Habits.Habit, required: true
  attr :rest, :global

  def tile(assigns) do
    ~H"""
    <button
      type="button"
      class="tile"
      style={"--tile-color: #{TileColor.css(@habit.urgency.progress)}; --tail: #{TileColor.percent(@habit.urgency.progress)}%"}
      {@rest}
    >
      <span class="tile-name" phx-no-format><span><.habit_icon name={@habit.icon} />{@habit.name}</span></span>
      <span class="tile-time">{Format.time_left(@habit.urgency)}</span>
      <span class="tile-tail" aria-hidden="true"></span>
    </button>
    """
  end

  @doc """
  The icon of a habit, as large as the text it is in. Shows nothing without one,
  or if it doesn't exist anymore.
  """
  attr :name, :string, required: true

  def habit_icon(assigns) do
    assigns = assign(assigns, shapes: assigns.name && Icon.shapes(assigns.name))

    ~H"""
    <svg :if={@shapes} class="habit-icon" viewBox="0 0 24 24" aria-hidden="true">{raw(@shapes)}</svg>
    """
  end

  @doc """
  Says what was just recorded and offers to take it back.
  """
  attr :undo, :map, default: nil

  def undo_toast(assigns) do
    ~H"""
    <div class="undo-toast" role="status">
      <div :if={@undo} id="undo">
        <span>{@undo.message}</span>
        <button type="button" phx-click="undo">Undo</button>
      </div>
    </div>
    """
  end

  @doc """
  The fields shared by the forms for new and existing habits.
  """
  # The description has no maxlength, because that silently cuts off what is pasted
  attr :form, Phoenix.HTML.Form, required: true
  attr :groups, :list, required: true
  attr :new_group?, :boolean, required: true, doc: "whether to ask for the name of a new group"
  attr :icons, :map, required: true, doc: "the icons to choose from, when open"
  attr :today, Date, required: true

  def habit_fields(assigns) do
    assigns = assign(assigns, kind: kind(assigns.form))

    ~H"""
    <.input
      field={@form[:name]}
      label={
        if(@kind == "once", do: "What do you need to do?", else: "What do you want to keep up with?")
      }
      placeholder={if(@kind == "once", do: "Renew the passport", else: "Call mom")}
      autocomplete="off"
      maxlength="100"
      required
      phx-mounted={JS.focus()}
    />
    <.input
      :if={@kind == "once"}
      field={@form[:due_on]}
      type="date"
      label="When is it due?"
      min={@form.data.added_on || @today}
      required
    />
    <.schedule_fields :if={@kind == "schedule"} form={@form} />
    <fieldset :if={@kind == "interval"}>
      <legend class="label">How often, at least?</legend>
      <div class="grid grid-cols-[6rem_1fr] gap-2">
        <.input
          field={@form[:interval_count]}
          type="number"
          min="1"
          max="999"
          aria-label="Number"
          required
        />
        <.input
          field={@form[:interval_unit]}
          type="select"
          options={[Days: "day", Weeks: "week", Months: "month", Years: "year"]}
          aria-label="Unit"
        />
      </div>
    </fieldset>
    <.input
      field={@form[:group_id]}
      type="select"
      label="Group"
      value={if(@new_group?, do: "new", else: @form[:group_id].value)}
      options={
        [{"No group", ""}] ++ Enum.map(@groups, &{&1.name, &1.id}) ++ [{"New group\u2026", "new"}]
      }
    />
    <.input
      :if={@new_group?}
      field={@form[:new_group_name]}
      label="Name of the new group"
      placeholder="Kitchen"
      autocomplete="off"
      maxlength="50"
      required
    />
    <.icon_field field={@form[:icon]} icons={@icons} />
    <.input
      field={@form[:description]}
      type="textarea"
      label="Description (optional)"
      rows="3"
    />
    """
  end

  attr :form, Phoenix.HTML.Form, required: true

  # Starts without a choice, because a wrong day is easy to miss
  defp schedule_fields(assigns) do
    assigns = assign(assigns, schedule: to_string(assigns.form[:schedule].value))

    ~H"""
    <fieldset id="schedule">
      <legend class="label">How often?</legend>
      <.input
        field={@form[:schedule]}
        type="select"
        options={[
          {"Every week", "weekly"},
          {"Every month, on a day", "monthly"},
          {"Every month, on a weekday", "monthly_weekday"},
          {"Every year", "yearly"}
        ]}
        aria-label="Schedule"
      />
      <div class="grid grid-cols-2 gap-2">
        <.input
          :if={@schedule == "monthly_weekday"}
          field={@form[:on_week]}
          type="select"
          prompt="Which one?"
          options={Format.weeks()}
          aria-label="Which one in the month"
          required
        />
        <.input
          :if={@schedule in ["weekly", "monthly_weekday"]}
          field={@form[:on_weekday]}
          type="select"
          prompt="Which weekday?"
          options={Format.weekdays()}
          aria-label="Weekday"
          required
        />
        <.input
          :if={@schedule == "yearly"}
          field={@form[:on_month]}
          type="select"
          prompt="Which month?"
          options={Format.months()}
          aria-label="Month"
          required
        />
        <.input
          :if={@schedule in ["monthly", "yearly"]}
          field={@form[:on_day]}
          type="select"
          prompt="Which day?"
          options={days(@schedule)}
          aria-label="Day"
          required
        />
      </div>
      <p
        :if={@schedule == "monthly" and to_string(@form[:on_day].value) in ["29", "30"]}
        id="short-months"
        class="mb-3"
      >
        In shorter months it is due on the last day.
      </p>
    </fieldset>
    """
  end

  defp days("yearly"), do: Enum.map(1..31, &{&1, &1})

  defp days("monthly"),
    do: Enum.map(1..30, &{Format.ordinal(&1), &1}) ++ [{"Last day (31st)", 31}]

  @doc """
  The kind of habit that the form is for, as text.
  """
  def kind(form), do: to_string(form[:kind].value)

  @doc """
  The choice between kinds of habits. Something to do once stays that, and nothing
  else can become it.
  """
  attr :field, Phoenix.HTML.FormField, required: true
  attr :new?, :boolean, required: true

  def kind_field(assigns) do
    ~H"""
    <fieldset id="kind" class="mb-3 flex flex-wrap gap-x-6 gap-y-2">
      <legend class="label mb-1">Does it repeat?</legend>
      <label
        :for={{kind, text} <- kinds(@new?)}
        class="flex cursor-pointer items-center gap-2"
      >
        <input
          id={"kind-#{kind}"}
          type="radio"
          name={@field.name}
          value={kind}
          checked={to_string(@field.value) == to_string(kind)}
          class="radio"
        />
        {text}
      </label>
    </fieldset>
    """
  end

  defp kinds(true), do: kinds(false) ++ [once: "Once, by a date"]
  defp kinds(false), do: [interval: "Repeats after I do it", schedule: "On a schedule"]

  attr :field, Phoenix.HTML.FormField, required: true
  attr :icons, :map, required: true

  defp icon_field(assigns) do
    # The habit may have been saved before the icon was renamed
    assigns = assign(assigns, value: Icon.newest_name(assigns.field.value))

    ~H"""
    <fieldset class="mb-3">
      <legend class="label mb-1">Icon (optional)</legend>
      <%!-- Keeps the choice while it isn't among the icons below. If it is, that
      one comes later in the form and wins. --%>
      <input type="hidden" name={@field.name} value={@value} />
      <button
        id="icon-toggle"
        type="button"
        class="flex cursor-pointer items-center gap-2 underline"
        phx-click="toggle_icons"
        aria-expanded={to_string(@icons != nil)}
        aria-controls="icon-choice"
      >
        <span :if={@value not in [nil, ""]} class="text-2xl">
          <.habit_icon name={@value} />
        </span>
        {cond do
          @icons -> "Hide icons"
          @value in [nil, ""] -> "Choose an icon"
          true -> "Change icon"
        end}
      </button>
      <div :if={@icons} id="icon-choice" class="mt-2">
        <%!-- Belongs to a form of its own, so that Enter doesn't save the habit --%>
        <input
          form="icon-search"
          id="icon-query"
          type="search"
          name="query"
          value={@icons.query}
          class="input w-full"
          placeholder="Search, for example water"
          aria-label="Search icons"
          autocomplete="off"
          maxlength="50"
          phx-debounce="150"
        />
        <div id="icons" class="icons">
          <label id="icon-option-none" class="icon-choice icon-choice-none">
            <input
              id="icon-radio-none"
              type="radio"
              name={@field.name}
              value=""
              checked={@value in [nil, ""]}
            />
            <span>No icon</span>
          </label>
          <%!-- Without ids the browser would reuse one choice for another while
          searching, but keep the value of the one that has the focus --%>
          <label
            :for={name <- @icons.names}
            :key={name}
            id={"icon-option-#{name}"}
            class="icon-choice"
            title={words(name)}
          >
            <input
              id={"icon-radio-#{name}"}
              type="radio"
              name={@field.name}
              value={name}
              checked={@value == name}
              aria-label={words(name)}
            />
            <span><.habit_icon name={name} /></span>
          </label>
          <button
            :if={@icons.more?}
            id="more-icons"
            type="button"
            class="col-span-full cursor-pointer py-2 underline"
            phx-click="more_icons"
          >
            Show more
          </button>
        </div>
        <p id="no-icons" role="status">{if(@icons.names == [], do: "No icons match.")}</p>
      </div>
      <p :for={{message, _} <- @field.errors} class="mt-1 text-error">{"Icon #{message}"}</p>
    </fieldset>
    """
  end

  defp words(name), do: String.replace(name, "-", " ")

  @doc """
  A dialog over the page. Escape, the close button and clicking outside all
  go to `close`.
  """
  attr :id, :string, required: true
  attr :title, :string, required: true
  attr :close, :string, required: true
  slot :inner_block, required: true

  def dialog(assigns) do
    ~H"""
    <div class="dialog-backdrop" phx-window-keydown={JS.patch(@close)} phx-key="Escape">
      <.focus_wrap
        id={@id}
        role="dialog"
        aria-modal="true"
        aria-labelledby={"#{@id}-title"}
        class="dialog"
        phx-click-away={JS.patch(@close)}
      >
        <div class="mb-4 flex items-start justify-between gap-4">
          <h2 id={"#{@id}-title"} class="text-2xl font-bold">{@title}</h2>
          <.link patch={@close} aria-label="Close" class="order-last p-1">
            <.icon name="hero-x-mark" class="size-6" />
          </.link>
        </div>
        {render_slot(@inner_block)}
      </.focus_wrap>
    </div>
    """
  end
end
