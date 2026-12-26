local modules = require("helpers.modules")
local SwitcherHarness = require("helpers.switcher_harness")

local event_prefix = "workspace_manager.workspace_switcher."

describe("workspace switcher", function()
  after_each(modules.reset)

  local function prefix_color(switcher, index, prefix)
    local parts = switcher.formatted[switcher.selector.choices[index].label]
    local foreground
    for _, part in ipairs(parts) do
      if part == "ResetAttributes" then foreground = nil end
      if part.Foreground then
        foreground = part.Foreground.AnsiColor or part.Foreground.Color
      end
      if part.Text == prefix then return foreground end
    end
    error("prefix was not formatted: " .. prefix)
  end

  local function assert_flat_format_items(parts)
    assert.is_table(parts)
    for _, part in ipairs(parts) do
      assert.is_nil(part[1], "format list contained a nested item list")
    end
  end

  it("orders choices, formats counts, and builds configurable hints", function()
    local switcher = SwitcherHarness.new({
      current_workspace = "live_current",
      live_workspaces = { "live_current", "live_other" },
      saved_workspaces = { "saved_archive" },
      suggestions = {
        {
          name = "suggested_project",
          kind = "suggestion",
          provider = "custom",
        },
      },
    })
    local settings = switcher.settings
    settings.workspace_switcher_sort = "alphabetical"
    settings.show_current_workspace_in_switcher = true
    settings.show_current_workspace_hint = true
    settings.show_switcher_hints = true
    settings.workspace_count_format = "full"
    settings.workspace_icon, settings.workspace_icon_current = "W ", "C "
    settings.entry_icon = "E "
    settings.start_in_fuzzy_mode = true
    settings.switcher_keys = {
      delete = false,
      new = { key = "a", mods = "ALT" },
    }

    switcher:open()

    assert.are.equal(1, #switcher:get_calls("data.alphabetical"))
    assert.is_true(switcher.selector.fuzzy)
    assert.are.same({
      "C live_current  current",
      "W live_other (2 tabs, 3 panes)",
      "○ saved_archive",
      "E suggested_project",
    }, {
      switcher.selector.choices[1].label,
      switcher.selector.choices[2].label,
      switcher.selector.choices[3].label,
      switcher.selector.choices[4].label,
    })
    local ids = {}
    for _, row in ipairs(switcher.selector.choices) do
      assert.is_nil(ids[row.id])
      ids[row.id] = true
    end
    assert.are.equal(
      "live_current | ^U=unload M-a=new ^P=path ^R=rename | Esc=cancel",
      switcher.selector.description
    )
    assert.are.equal(
      "live_current | ^U=unload M-a=new ^P=path ^R=rename | Switch to: ",
      switcher.selector.fuzzy_description
    )

    settings.switcher_keys.unload = false
    switcher:open()
    assert.is_nil(switcher.selector.description:find("unload", 1, true))
    settings.switcher_keys.unload = { key = "x", mods = "ALT", hint = "drop" }
    switcher:open()
    assert.is_truthy(switcher.selector.description:find("M-x=drop", 1, true))
    settings.switcher_keys.unload = nil
    settings.workspace_count_format = "compact"
    switcher:open()
    assert.are.equal("W live_other (2t 3p)", switcher.selector.choices[2].label)
    settings.workspace_count_format = nil
    switcher:open()
    assert.are.equal("W live_other", switcher.selector.choices[2].label)
  end)

  it("formats category status and aligns custom-width icons", function()
    local switcher = SwitcherHarness.new({
      current_workspace = "live_current",
      live_workspaces = { "live_current", "live_other" },
      saved_workspaces = { "saved_archive" },
      suggestions = {
        {
          name = "suggested_project",
          kind = "suggestion",
          provider = "custom",
        },
      },
    })
    local settings = switcher.settings
    settings.show_current_workspace_in_switcher = true
    settings.workspace_status_format = "icons"
    settings.workspace_count_format = "compact"
    switcher:open()

    assert.are.same({
      "● live_current  current",
      "● live_other (2t 3p)",
      "○ saved_archive",
      "· suggested_project",
    }, {
      switcher.selector.choices[1].label,
      switcher.selector.choices[2].label,
      switcher.selector.choices[3].label,
      switcher.selector.choices[4].label,
    })
    assert.are.equal("Green", prefix_color(switcher, 1, "●"))
    assert.are.equal("Purple", prefix_color(switcher, 3, "○"))
    assert.is_nil(prefix_color(switcher, 4, "·"))

    settings.colors = {
      workspace_status_live = "Green",
      workspace_status_saved = "#ff9e64",
      workspace_status_path = { { Foreground = { Color = "#e0af68" } } },
      workspace_icon = "Red",
      workspace_name = "Blue",
      workspace_current_marker = "Yellow",
    }
    switcher:open()
    assert.are.equal("Green", prefix_color(switcher, 2, "●"))
    assert.are.equal("#ff9e64", prefix_color(switcher, 3, "○"))
    assert.are.equal("#e0af68", prefix_color(switcher, 4, "·"))

    settings.workspace_count_format = nil
    settings.workspace_icon, settings.workspace_icon_current = "界  ", "C "
    settings.workspace_icon_saved = "◇"
    settings.entry_icon = ""
    switcher:open()
    assert.are.same({
      "C  live_current  current",
      "界 live_other",
      "◇  saved_archive",
      "   suggested_project",
    }, {
      switcher.selector.choices[1].label,
      switcher.selector.choices[2].label,
      switcher.selector.choices[3].label,
      switcher.selector.choices[4].label,
    })

    settings.workspace_status_format = "words"
    switcher:open()
    assert.are.same({
      "[live] live_other",
      "[disk] saved_archive",
      "[path] suggested_project",
    }, {
      switcher.selector.choices[2].label,
      switcher.selector.choices[3].label,
      switcher.selector.choices[4].label,
    })

    settings.workspace_status_format = "invalid"
    assert.has_error(function() switcher:open() end)
  end)

  it("flattens structured switcher, legend, and prompt styles", function()
    local switcher = SwitcherHarness.new({
      current_workspace = "live_current",
      live_workspaces = { "live_current", "live_other" },
      saved_workspaces = {},
    })
    switcher.settings.show_current_workspace_hint = true
    switcher.settings.show_switcher_hints = false
    switcher.settings.colors = {
      prompt_accent = {
        { Foreground = { Color = "#50fa7b" } },
        { Attribute = { Intensity = "Bold" } },
      },
      prompt_heading = {
        { Attribute = { Intensity = "Bold" } },
      },
      muted = {
        { Foreground = { Color = "#6272a4" } },
        { Attribute = { Intensity = "Half" } },
      },
    }

    switcher:open()
    assert.are.equal("live_current | Esc=cancel", switcher.selector.description)
    assert_flat_format_items(switcher.formatted[switcher.selector.description])
    assert_flat_format_items(
      switcher.formatted[switcher.selector.fuzzy_description]
    )

    local config = require("workspace_manager.config")
    local legend = config.get_switcher_legend()
    assert.are.equal(
      "  ^D=del  ^U=unload  ^N=new  ^P=path  ^R=rename  Esc=cancel",
      legend
    )
    assert_flat_format_items(switcher.formatted[legend])

    switcher:perform_switcher_action("rename", "live_other")
    assert.are.equal(
      "Renaming: live_other | Enter new name:",
      switcher.prompt.description
    )
    assert_flat_format_items(switcher.formatted[switcher.prompt.description])

    local missing_directory = SwitcherHarness.new({
      current_workspace = "live_current",
      live_workspaces = { "live_current", "live_other" },
      saved_workspaces = {},
      directory_exists = false,
    })
    missing_directory:perform_switcher_action("new_at_path", "live_other")
    missing_directory:submit_prompt("~/new")
    assert.are.equal(
      "Directory does not exist: ~/new. Create it?",
      missing_directory.selector.description
    )
    assert_flat_format_items(
      missing_directory.formatted[missing_directory.selector.description]
    )
  end)

  it("filters by path or callback and reports an empty result", function()
    local switcher = SwitcherHarness.new({
      current_workspace = "live_current",
      live_workspaces = { "live_current", "live_other" },
      saved_workspaces = { "saved_archive" },
      suggestions = {
        { name = "suggested_named", kind = "suggestion", provider = "custom" },
        {
          name = "~/raw",
          path = "~/raw",
          kind = "suggestion",
          provider = "custom",
        },
      },
    })
    switcher.settings.filter_choices = { "/home/test/raw" }
    switcher:open()
    assert.are.equal(3, #switcher.selector.choices)
    assert.is_truthy(switcher.selector.choices[3].label:find("~/raw", 1, true))
    assert.are.equal("Enter=switch | Esc=cancel", switcher.selector.description)
    assert.are.equal("Switch to: ", switcher.selector.fuzzy_description)

    switcher.settings.filter_choices = nil
    switcher.settings.show_switcher_hints = true
    switcher.settings.show_current_workspace_hint = false
    switcher:open()
    assert.are.equal(
      "^D=del ^U=unload ^N=new ^P=path ^R=rename | Switch to: ",
      switcher.selector.fuzzy_description
    )

    switcher.settings.filter_choices = function(choice)
      return choice.name == "live_other"
    end
    switcher:open()
    assert.is_truthy(
      switcher.selector.choices[1].label:find("live_other", 1, true)
    )

    switcher.settings.filter_choices = function() return false end
    switcher.selector = nil
    switcher:open()
    assert.is_nil(switcher.selector)
    assert.are.equal(
      "No other workspaces available",
      switcher:get_calls("notify")[1][1]
    )
  end)

  it("resolves distinct selector rows to their own suggestion paths", function()
    local switcher = SwitcherHarness.new({
      current_workspace = "live_current",
      live_workspaces = { "live_current", "live_other" },
      saved_workspaces = {},
      suggestions = {
        {
          name = "shared",
          path = "~/first",
          kind = "suggestion",
          provider = "custom",
        },
        {
          name = "shared",
          path = "~/second",
          kind = "suggestion",
          provider = "custom",
        },
      },
    })

    switcher:select_suggestion({ name = "shared", path = "~/second" })

    assert.are.equal("shared", switcher:current_workspace())
    assert.are.same({ "shared", "/home/test/second" }, {
      switcher:get_calls("state.set_path")[1][1],
      switcher:get_calls("state.set_path")[1][2],
    })
  end)

  it("prompts how to resolve a suggestion name conflict", function()
    local switcher = SwitcherHarness.new({
      current_workspace = "live_current",
      live_workspaces = { "live_current", "live_other" },
      saved_workspaces = {},
      suggestions = {
        {
          name = "live_other",
          path = "~/elsewhere",
          kind = "suggestion",
          provider = "custom",
        },
      },
    })

    switcher:select_suggestion({ name = "live_other", path = "~/elsewhere" })

    assert.are.equal("Workspace name conflict", switcher.selector.title)
    assert.are.same({
      "Create with a new name",
      "Switch existing",
      "Cancel",
    }, {
      switcher.selector.choices[1].label,
      switcher.selector.choices[2].label,
      switcher.selector.choices[3].label,
    })
    switcher.selector.action(switcher.window, switcher.pane, "create_new")
    switcher:submit_prompt("elsewhere_new")

    assert.are.equal("elsewhere_new", switcher:current_workspace())
    assert.are.same({ "elsewhere_new", "/home/test/elsewhere" }, {
      switcher:get_calls("state.set_path")[1][1],
      switcher:get_calls("state.set_path")[1][2],
    })
  end)

  it(
    "switches to the existing workspace or cancels a suggestion conflict",
    function()
      local existing = SwitcherHarness.new({
        current_workspace = "live_current",
        live_workspaces = { "live_current", "live_other" },
        saved_workspaces = {},
        suggestions = {
          {
            name = "live_other",
            path = "~/elsewhere",
            kind = "suggestion",
            provider = "custom",
          },
        },
      })
      existing:select_suggestion({ name = "live_other", path = "~/elsewhere" })
      existing.selector.action(
        existing.window,
        existing.pane,
        "switch_existing"
      )
      assert.are.equal("live_other", existing:current_workspace())
      assert.are.equal(
        1,
        #existing:get_events("workspace_manager.workspace_switcher.selected")
      )
      assert.are.equal(0, #existing:get_calls("state.set_path"))

      local saved = SwitcherHarness.new({
        current_workspace = "live_current",
        live_workspaces = { "live_current", "live_other" },
        saved_workspaces = { "saved_archive" },
        suggestions = {
          {
            name = "saved_archive",
            path = "~/archive-source",
            kind = "suggestion",
            provider = "custom",
          },
        },
      })
      saved:select_suggestion({
        name = "saved_archive",
        path = "~/archive-source",
      })
      saved.selector.action(saved.window, saved.pane, "switch_existing")
      assert.are.equal("saved_archive", saved:current_workspace())
      assert.are.equal(1, #saved:get_calls("state.restore"))

      local canceled = SwitcherHarness.new({
        current_workspace = "live_current",
        live_workspaces = { "live_current", "live_other" },
        saved_workspaces = {},
        suggestions = {
          {
            name = "live_other",
            path = "~/elsewhere",
            kind = "suggestion",
            provider = "custom",
          },
        },
      })
      canceled:select_suggestion({ name = "live_other", path = "~/elsewhere" })
      canceled.selector.action(canceled.window, canceled.pane, "cancel")
      assert.are.equal("live_current", canceled:current_workspace())
      assert.are.equal(0, #canceled:get_calls("state.set_path"))
      assert.are.equal(
        1,
        #canceled:get_events("workspace_manager.switcher.canceled")
      )
    end
  )

  it("routes live, saved, custom, path, and zoxide selections", function()
    local switcher = SwitcherHarness.new({
      current_workspace = "live_current",
      live_workspaces = { "live_current", "live_other" },
      saved_workspaces = { "saved_archive" },
      saved_focus = true,
    })
    switcher:select_workspace("live_other")
    assert.are.equal("live_other", switcher:current_workspace())
    assert.are.equal(1, #switcher:get_events(event_prefix .. "selected"))
    assert.are.equal(1, #switcher:get_calls("focus"))

    local cases = {
      {
        name = "saved_archive",
        kind = "workspace",
        saved_workspaces = { "saved_archive" },
        event = "created",
        restores = 1,
      },
      {
        name = "suggested_custom",
        kind = "suggestion",
        suggestions = {
          {
            name = "suggested_custom",
            kind = "suggestion",
            provider = "custom",
          },
        },
        event = "created",
        restores = 1,
        root = "/home/test",
      },
      {
        name = "suggested_project",
        kind = "suggestion",
        suggestions = {
          {
            name = "suggested_project",
            path = "~/project",
            kind = "suggestion",
            provider = "custom",
          },
        },
        event = "created",
        restores = 1,
        path = "/home/test/project",
        root = "/home/test/project",
      },
      {
        name = "suggested_zoxide",
        kind = "suggestion",
        providers = {
          {
            name = "zoxide",
            opts = { path = "zoxide" },
            collect = function() return {} end,
          },
        },
        suggestions = {
          {
            name = "suggested_zoxide",
            path = "~/zoxide",
            kind = "suggestion",
            provider = "zoxide",
          },
        },
        event = "created",
        restores = 1,
        path = "/home/test/zoxide",
        root = "/home/test/zoxide",
        zoxide_path = "~/zoxide",
      },
    }

    for _, scenario in ipairs(cases) do
      local scenario_switcher = SwitcherHarness.new({
        current_workspace = "live_current",
        live_workspaces = { "live_current", "live_other" },
        saved_workspaces = scenario.saved_workspaces or {},
        suggestions = scenario.suggestions or {},
        providers = scenario.providers,
      })
      if scenario.kind == "workspace" then
        scenario_switcher:select_workspace(scenario.name)
      else
        scenario_switcher:select_suggestion({
          name = scenario.name,
          path = scenario.suggestions[1].path,
        })
      end

      assert.are.equal(scenario.name, scenario_switcher:current_workspace())
      local completion =
        scenario_switcher:get_events(event_prefix .. scenario.event)[1]
      assert.are.equal(scenario.name, completion[3])
      assert.are.equal(
        scenario.restores,
        #scenario_switcher:get_calls("state.restore")
      )
      if scenario.root then
        assert.are.same({ scenario.name, scenario.root }, {
          scenario_switcher:get_calls("state.set_path")[1][1],
          scenario_switcher:get_calls("state.set_path")[1][2],
        })
      else
        assert.are.equal(0, #scenario_switcher:get_calls("state.set_path"))
      end
      if scenario.zoxide_path then
        assert.are.equal(
          scenario.zoxide_path,
          scenario_switcher:get_calls("command")[1][1][4]
        )
      end
    end

    local no_session = SwitcherHarness.new({
      current_workspace = "live_current",
      live_workspaces = { "live_current", "live_other" },
      saved_workspaces = {},
      session_enabled = false,
      suggestions = {
        { name = "suggested_custom", kind = "suggestion", provider = "custom" },
      },
    })
    no_session:select_suggestion({ name = "suggested_custom", path = nil })
    assert.are.equal(0, #no_session:get_calls("state.save"))
    assert.are.equal(0, #no_session:get_calls("state.restore"))

    local excluded_source = SwitcherHarness.new({
      current_workspace = "live_current",
      live_workspaces = { "live_current", "live_other" },
      saved_workspaces = {},
      excluded_workspace = "live_current",
    })
    excluded_source:select_workspace("live_other")
    assert.are.equal(0, #excluded_source:get_calls("state.save"))
  end)

  it(
    "handles creation prompts, directory confirmation, and cancellation",
    function()
      local named_creation = SwitcherHarness.new({
        current_workspace = "live_current",
        live_workspaces = { "live_current", "live_other" },
        saved_workspaces = {},
      })
      named_creation:perform_switcher_action("new", "live_other")
      named_creation:submit_prompt("created_workspace")
      assert.are.equal("created_workspace", named_creation:current_workspace())
      assert.are.equal(1, #named_creation:get_events(event_prefix .. "created"))
      assert.are.same({ "created_workspace", "/home/test" }, {
        named_creation:get_calls("state.set_path")[1][1],
        named_creation:get_calls("state.set_path")[1][2],
      })

      local path_creation = SwitcherHarness.new({
        current_workspace = "live_current",
        live_workspaces = { "live_current", "live_other" },
        saved_workspaces = {},
      })
      path_creation:perform_switcher_action("new_at_path", "live_other")
      path_creation:submit_prompt("~/new")
      assert.are.equal("~/new", path_creation:current_workspace())
      assert.are.same({ "~/new", "/home/test/new" }, {
        path_creation:get_calls("state.set_path")[1][1],
        path_creation:get_calls("state.set_path")[1][2],
      })
      assert.are.equal(
        4,
        path_creation:get_events(event_prefix .. "created")[1].n
      )

      for _, answer in ipairs({ "yes", "no", "cancel", "failure" }) do
        local directory_creation = SwitcherHarness.new({
          current_workspace = "live_current",
          live_workspaces = { "live_current", "live_other" },
          saved_workspaces = {},
          directory_exists = false,
          create_directory_ok = answer ~= "failure",
          providers = {
            {
              name = "zoxide",
              opts = { path = "zoxide" },
              collect = function() return {} end,
            },
          },
        })
        directory_creation:perform_switcher_action("new_at_path", "live_other")
        directory_creation:submit_prompt("~/new")
        assert.are.equal("Create directory", directory_creation.selector.title)
        directory_creation:confirm_directory(
          answer == "failure" and "yes" or answer
        )

        if answer == "yes" then
          assert.are.equal("~/new", directory_creation:current_workspace())
          assert.are.equal(
            "/home/test/new",
            directory_creation:get_calls("directory.create")[1][1]
          )
          assert.are.equal(
            "~/new",
            directory_creation:get_calls("command")[1][1][4]
          )
          assert.are.equal(
            1,
            #directory_creation:get_events(event_prefix .. "created")
          )
        else
          assert.are.equal(
            "live_current",
            directory_creation:current_workspace()
          )
          assert.are.equal(0, #directory_creation:get_calls("state.save"))
          if answer == "failure" then
            assert.are.equal(1, #directory_creation:get_calls("notify"))
          end
        end
      end

      for _, action_name in ipairs({ "new", "new_at_path", "rename" }) do
        local canceled_prompt = SwitcherHarness.new({
          current_workspace = "live_current",
          live_workspaces = { "live_current", "live_other" },
          saved_workspaces = {},
        })
        canceled_prompt:perform_switcher_action(action_name, "live_other")
        canceled_prompt:submit_prompt("")
        assert.are.equal("live_current", canceled_prompt:current_workspace())
        canceled_prompt:run_pending_timer()
        assert.are.equal("Workspace Switcher", canceled_prompt.selector.title)
      end

      local canceled_selection = SwitcherHarness.new({
        current_workspace = "live_current",
        live_workspaces = { "live_current", "live_other" },
        saved_workspaces = {},
      })
      canceled_selection:open()
      canceled_selection.selector.action(
        canceled_selection.window,
        canceled_selection.pane,
        nil,
        nil
      )
      assert.are.equal(
        1,
        #canceled_selection:get_events("workspace_manager.switcher.canceled")
      )
      assert.are.equal(0, #canceled_selection.timers)
      assert.are.equal(0, #canceled_selection:get_calls("state.delete"))
      canceled_selection:select_workspace("live_other")
      assert.are.equal("live_other", canceled_selection:current_workspace())
    end
  )

  it(
    "protects current and custom entries while deleting valid targets",
    function()
      local targets = {
        { name = "live_current", kind = "workspace", protected = true },
        { name = "suggested_custom", kind = "suggestion", protected = true },
        { name = "saved_archive", kind = "workspace" },
        { name = "live_other", kind = "workspace", live = true },
      }
      for _, target in ipairs(targets) do
        local switcher = SwitcherHarness.new({
          current_workspace = "live_current",
          live_workspaces = { "live_current", "live_other" },
          saved_workspaces = { "saved_archive" },
          show_current_workspace_in_switcher = true,
          suggestions = {
            {
              name = "suggested_custom",
              kind = "suggestion",
              provider = "custom",
            },
          },
          workspace_access_times = {
            live_current = 1,
            live_other = 2,
            saved_archive = 3,
          },
          workspace_paths = {
            live_current = "/work/current",
            live_other = "/work/other",
            saved_archive = "/work/archive",
          },
        })
        switcher:perform_switcher_action("delete", target.name)
        if target.protected then
          assert.are.equal(0, #switcher:get_calls("state.delete"))
          assert.are.equal(1, #switcher:get_calls("notify"))
        else
          assert.are.equal(
            target.name,
            switcher:get_calls("state.delete")[1][1]
          )
          assert.are.equal(
            target.name,
            switcher:get_calls("state.remove_path")[1][1]
          )
          assert.is_nil(
            switcher.wezterm_stub.GLOBAL.workspace_paths[target.name]
          )
          assert.is_nil(
            switcher.wezterm_stub.GLOBAL.workspace_access_times[target.name]
          )
          assert.are.equal(1, #switcher:get_events(event_prefix .. "deleted"))
          if target.live then
            assert.are.equal(3, #switcher:get_calls("command"))
          end
        end
        switcher:run_pending_timer()
        assert.are.equal("Workspace Switcher", switcher.selector.title)
      end
    end
  )

  it("unloads only live targets and preserves state on failures", function()
    local successful_unload = SwitcherHarness.new({
      current_workspace = "live_current",
      live_workspaces = { "live_current", "live_other" },
      saved_workspaces = { "saved_archive" },
      workspace_access_times = { live_current = 1, live_other = 2 },
      workspace_paths = { live_other = "/work/other" },
    })
    successful_unload:perform_switcher_action("unload", "live_other")
    assert.are.equal(
      "live_other",
      successful_unload:get_calls("state.save")[1][1]
    )
    assert.are.equal(3, #successful_unload:get_calls("command"))
    assert.are.equal(0, #successful_unload:get_calls("state.delete"))
    assert.are.equal(
      "live_other",
      successful_unload:get_calls("state.remove_path")[1][1]
    )
    assert.is_nil(
      successful_unload.wezterm_stub.GLOBAL.workspace_paths.live_other
    )
    assert.are.equal(
      2,
      successful_unload.wezterm_stub.GLOBAL.workspace_access_times.live_other
    )
    assert.are.equal(
      1,
      #successful_unload:get_events(event_prefix .. "unloaded")
    )
    local unload_order = {}
    for _, activity in ipairs(successful_unload:call_order()) do
      if
        activity == "state.save"
        or activity == "command"
        or activity == "state.remove_path"
        or activity == event_prefix .. "unloaded"
      then
        table.insert(unload_order, activity)
      end
    end
    assert.are.same({
      "state.save",
      "command",
      "command",
      "command",
      "state.remove_path",
      event_prefix .. "unloaded",
    }, unload_order)
    successful_unload:run_pending_timer()

    for _, options in ipairs({
      { session_enabled = false },
      { excluded_workspace = "live_other" },
    }) do
      options.current_workspace = "live_current"
      options.live_workspaces = { "live_current", "live_other" }
      options.saved_workspaces = {}
      local without_save = SwitcherHarness.new(options)
      without_save:perform_switcher_action("unload", "live_other")
      assert.are.equal(0, #without_save:get_calls("state.save"))
      assert.are.equal(3, #without_save:get_calls("command"))
      assert.are.equal(1, #without_save:get_events(event_prefix .. "unloaded"))
      assert.are.equal(
        "live_other",
        without_save:get_calls("state.remove_path")[1][1]
      )
    end

    for _, failure in ipairs({ "save", "list", "kill" }) do
      local failed_unload = SwitcherHarness.new({
        current_workspace = "live_current",
        live_workspaces = { "live_current", "live_other" },
        saved_workspaces = {},
        save_ok = failure ~= "save",
        list_ok = failure ~= "list",
        kill_fail_id = failure == "kill" and 21 or nil,
        workspace_access_times = { live_current = 1, live_other = 2 },
      })
      failed_unload:perform_switcher_action("unload", "live_other")
      assert.are.equal(0, #failed_unload:get_events(event_prefix .. "unloaded"))
      assert.are.equal(0, #failed_unload:get_calls("state.remove_path"))
      assert.are.equal(0, #failed_unload:get_calls("state.delete"))
      assert.are.equal(
        2,
        failed_unload.wezterm_stub.GLOBAL.workspace_access_times.live_other
      )
      assert.are.equal(
        failure == "save" and 0 or failure == "list" and 1 or 3,
        #failed_unload:get_calls("command")
      )
      assert.is_true(#failed_unload:get_calls("notify") >= 1)
    end

    local invalid_targets = {
      "live_current",
      "saved_archive",
      "suggested_custom",
    }
    for _, target_name in ipairs(invalid_targets) do
      local invalid_unload = SwitcherHarness.new({
        current_workspace = "live_current",
        live_workspaces = { "live_current", "live_other" },
        saved_workspaces = { "saved_archive" },
        show_current_workspace_in_switcher = target_name == "live_current",
        suggestions = {
          {
            name = "suggested_custom",
            kind = "suggestion",
            provider = "custom",
          },
        },
      })
      invalid_unload:perform_switcher_action("unload", target_name)
      assert.are.equal(0, #invalid_unload:get_calls("state.save"))
      assert.are.equal(0, #invalid_unload:get_calls("command"))
      assert.are.equal(1, #invalid_unload:get_calls("notify"))
      invalid_unload:run_pending_timer()
    end
  end)

  it(
    "unloads the current workspace into the previous live workspace",
    function()
      local switcher = SwitcherHarness.new({
        current_workspace = "live_current",
        live_workspaces = { "live_current", "live_other", "live_previous" },
        saved_workspaces = {},
        previous_workspace = "live_previous",
        workspace_paths = { live_current = "/work/current" },
      })
      switcher:unload_current_workspace()

      assert.are.equal("live_previous", switcher:current_workspace())
      assert.are.equal("live_current", switcher:get_calls("state.save")[1][1])
      assert.are.equal(switcher.window, switcher:get_calls("state.save")[1][2])
      assert.are.equal(3, #switcher:get_calls("command"))
      assert.are.same(
        { "wezterm", "cli", "kill-pane", "--pane-id=10" },
        switcher:get_calls("command")[2][1]
      )
      assert.are.same(
        { "wezterm", "cli", "kill-pane", "--pane-id=11" },
        switcher:get_calls("command")[3][1]
      )
      assert.are.equal(1, #switcher:get_events(event_prefix .. "unloaded"))
      assert.are.equal(
        "live_current",
        switcher:get_events(event_prefix .. "unloaded")[1][3]
      )
      assert.are.equal(
        "live_current",
        switcher:get_calls("state.remove_path")[1][1]
      )
      assert.is_nil(switcher.wezterm_stub.GLOBAL.workspace_paths.live_current)
      assert.is_nil(switcher.wezterm_stub.GLOBAL.previous_workspace)
    end
  )

  it(
    "does not unload the current workspace without a safe destination",
    function()
      local switcher = SwitcherHarness.new({
        current_workspace = "live_current",
        live_workspaces = { "live_current" },
        saved_workspaces = {},
      })
      switcher:unload_current_workspace()

      assert.are.equal("live_current", switcher:current_workspace())
      assert.are.equal(0, #switcher:get_calls("state.save"))
      assert.are.equal(0, #switcher:get_calls("command"))
      assert.are.equal(
        "No other workspace available",
        switcher:get_calls("notify")[1][1]
      )
    end
  )

  it("keeps the current workspace open when its unload save fails", function()
    local switcher = SwitcherHarness.new({
      current_workspace = "live_current",
      live_workspaces = { "live_current", "live_other" },
      saved_workspaces = {},
      save_ok = false,
    })
    switcher:unload_current_workspace()

    assert.are.equal("live_current", switcher:current_workspace())
    assert.are.equal(1, #switcher:get_calls("state.save"))
    assert.are.equal(0, #switcher:get_calls("command"))
    assert.are.equal(0, #switcher:get_events(event_prefix .. "unloaded"))
  end)

  it("renames the current workspace through the public action", function()
    local switcher = SwitcherHarness.new({
      current_workspace = "live_current",
      live_workspaces = { "live_current", "live_other" },
      saved_workspaces = {},
      workspace_access_times = { live_current = 1 },
      workspace_paths = { live_current = "/work/current" },
    })
    switcher:rename_current_workspace()
    switcher:submit_prompt("renamed_current")

    assert.are.equal("live_current", switcher:get_calls("rename")[1][1])
    assert.are.equal("renamed_current", switcher:get_calls("rename")[1][2])
    assert.are.equal("live_current", switcher:get_calls("state.rename")[1][1])
    assert.are.equal(
      "renamed_current",
      switcher:get_calls("state.rename")[1][2]
    )
    assert.are.same({ "live_current", "renamed_current" }, {
      switcher:get_calls("state.rename_path")[1][1],
      switcher:get_calls("state.rename_path")[1][2],
    })
    assert.are.equal(1, #switcher:get_events(event_prefix .. "renamed"))
    assert.are.equal(0, #switcher.timers)
  end)

  it("renames live and saved targets and rejects occupied names", function()
    for _, target in ipairs({
      { name = "live_other", mux_workspace = "live_other", access_time = 2 },
      { name = "saved_archive", access_time = 3 },
    }) do
      local switcher = SwitcherHarness.new({
        current_workspace = "live_current",
        live_workspaces = { "live_current", "live_other" },
        saved_workspaces = { "saved_archive" },
        mux_workspace = target.mux_workspace,
        workspace_access_times = { [target.name] = target.access_time },
        workspace_paths = { [target.name] = "/work/" .. target.name },
      })
      switcher:perform_switcher_action("rename", target.name)
      switcher:submit_prompt("renamed_workspace")
      assert.are.equal(target.name, switcher:get_calls("state.rename")[1][1])
      assert.are.equal(
        target.name,
        switcher:get_calls("state.rename_path")[1][1]
      )
      assert.are.equal(
        target.access_time,
        switcher.wezterm_stub.GLOBAL.workspace_access_times.renamed_workspace
      )
      assert.are.equal(
        "/work/" .. target.name,
        switcher.wezterm_stub.GLOBAL.workspace_paths.renamed_workspace
      )
      if target.mux_workspace then
        assert.are.equal(1, #switcher:get_calls("rename"))
      else
        assert.are.equal(0, #switcher:get_calls("rename"))
      end
      assert.are.equal(1, #switcher:get_events(event_prefix .. "renamed"))
      switcher:run_pending_timer()
    end

    for _, occupied_name in ipairs({ "live_current", "saved_archive" }) do
      local collision = SwitcherHarness.new({
        current_workspace = "live_current",
        live_workspaces = { "live_current", "live_other" },
        saved_workspaces = { "saved_archive" },
        mux_workspace = "live_other",
        workspace_paths = {
          live_current = "/work/current",
          live_other = "/work/other",
        },
      })
      collision:perform_switcher_action("rename", "live_other")
      collision:submit_prompt(occupied_name)

      assert.are.equal(0, #collision:get_calls("move_window"))
      assert.are.equal(0, #collision:get_calls("state.remove_path"))
      assert.are.equal(0, #collision:get_calls("state.rename_path"))
      assert.are.equal(0, #collision:get_events(event_prefix .. "renamed"))
      assert.are.equal(
        'Cannot rename: workspace "' .. occupied_name .. '" already exists',
        collision:get_calls("notify")[1][1]
      )
      assert.are.equal(
        "/work/other",
        collision.wezterm_stub.GLOBAL.workspace_paths.live_other
      )
      collision:run_pending_timer()
    end

    local suggestion = SwitcherHarness.new({
      current_workspace = "live_current",
      live_workspaces = { "live_current", "live_other" },
      saved_workspaces = {},
      suggestions = {
        { name = "suggested_custom", kind = "suggestion", provider = "custom" },
      },
    })
    suggestion:perform_switcher_action("rename", "suggested_custom")
    assert.is_nil(suggestion.prompt)
    assert.are.equal(1, #suggestion:get_calls("notify"))
    suggestion:run_pending_timer()
  end)
end)
