local modules = require("helpers.modules")
local fake_wezterm = require("helpers.fake_wezterm")

describe("workspace path canonicalization", function()
  local function load_helpers(target_triple, home_dir, settings)
    modules.reset()
    package.loaded.wezterm = fake_wezterm.new({
      target_triple = target_triple,
      home_dir = home_dir,
      mux = { get_workspace_names = function() return {} end },
    }).wezterm
    package.loaded["workspace_manager.settings"] = settings or {}
    return require("workspace_manager.helpers")
  end

  after_each(modules.reset)

  it("normalizes rooted POSIX paths lexically", function()
    local helpers = load_helpers("x86_64-unknown-linux-gnu", "/home/testuser")

    assert.are.equal(
      "/home/testuser/code/foo",
      helpers.canonicalize_workspace_path("~/code/../code/./foo/")
    )
    assert.are.equal(
      "/work/(test)[v2]{x}/folder.name,$ä/$project/%data%/y",
      helpers.canonicalize_workspace_path(
        "/work/(test)[v2]{x}/folder.name,$ä/$project/%data%/./x/../y"
      )
    )
    assert.are.equal("/", helpers.canonicalize_workspace_path("/../../"))
  end)

  it("normalizes Windows drive paths, separators, and ASCII case", function()
    local helpers =
      load_helpers("x86_64-pc-windows-msvc", "C:\\Users\\TestUser")

    assert.are.equal(
      "c:/users/testuser/code/foo",
      helpers.canonicalize_workspace_path(
        "~\\..\\TestUser\\code\\..\\code\\foo"
      )
    )
    assert.are.equal(
      "c:/code/(test)[v2]{x}/folder.name,$ä",
      helpers.canonicalize_workspace_path(
        "C:\\CODE\\(test)[v2]{x}\\folder.name,$ä\\"
      )
    )
    assert.are.equal(
      "c:/code/(test)[v2]{x}/folder.name,$ä",
      helpers.canonicalize_workspace_path(
        "c:/code/(test)[v2]{x}/folder.name,$ä"
      )
    )
    assert.are.equal(
      "c:/code/project",
      helpers.canonicalize_workspace_path("/C:/Code/Project")
    )
    assert.are.equal(
      "c:/work/$project/%data%/.config",
      helpers.canonicalize_workspace_path("C:\\WORK\\$Project\\%data%\\.config")
    )
  end)

  it(
    "normalizes valid UNC roots without treating special characters as patterns",
    function()
      local helpers =
        load_helpers("x86_64-pc-windows-msvc", "C:\\Users\\TestUser")

      assert.are.equal(
        "//server/share/(test)[v2]{x}/folder.name,$ä/$project",
        helpers.canonicalize_workspace_path(
          "\\\\Server\\Share\\(test)[v2]{x}\\folder.name,$ä\\$Project"
        )
      )
    end
  )

  it("rejects non-rooted, malformed, and variable-prefixed paths", function()
    local helpers =
      load_helpers("x86_64-pc-windows-msvc", "C:\\Users\\TestUser")

    for _, path in ipairs({
      "foo",
      ".\\foo",
      "C:foo",
      "\\foo",
      "$HOME/foo",
      "%USERPROFILE%\\foo",
      "\\\\server\\",
      "~other\\foo",
      "",
    }) do
      assert.is_nil(helpers.canonicalize_workspace_path(path))
    end
  end)

  it("expands and shortens home paths as separate results", function()
    local helpers = load_helpers("x86_64-unknown-linux-gnu", "/home/testuser")

    assert.are.equal(
      "/home/testuser/Code/api",
      helpers.expand_home_path("~/Code/api")
    )
    assert.are.equal(
      "~/Code/api",
      helpers.shorten_home_path("/home/testuser/Code/api")
    )
    assert.are.equal("~/Code/api", helpers.derive_workspace_name("~/Code/api"))
  end)

  it("derives Windows basenames without changing the expanded path", function()
    local helpers = load_helpers(
      "x86_64-pc-windows-msvc",
      "C:\\Users\\TestUser",
      { use_basename_for_workspace_names = true }
    )

    assert.are.equal(
      "C:\\Users\\TestUser\\Code\\api",
      helpers.expand_home_path("~\\Code\\api")
    )
    assert.are.equal(
      "~\\Code\\api",
      helpers.shorten_home_path("C:\\Users\\TestUser\\Code\\api")
    )
    assert.are.equal("api", helpers.derive_workspace_name("~\\Code\\api"))
  end)
end)
