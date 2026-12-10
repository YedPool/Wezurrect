-- Specs for init.lua's plugin-cache selection.
--
-- Regression: init.lua used to search only for the keyword "YedPool". A user
-- whose config requires their own fork (80avin/Wezurrect) still had a stale
-- YedPool cache installed; selection resolved to that stale cache, loading
-- its pre-fix submodule code and parking state (and 9 GB of unpruned dated
-- backups) there, while the loaded fork's fix never executed.
--
-- init.lua runs at load, so this spec loads it once with stubbed wezterm /
-- resurrect submodules, captures the chosen state dir, then restores every
-- global it touched (busted shares one Lua process across spec files).

package.path = table.concat({
  "./plugin/?.lua",
  "./plugin/?/init.lua",
  "../../plugin/?.lua",
  "../../plugin/?/init.lua",
}, ";") .. ";" .. package.path

-- Components as wezterm.plugin.list() reports them (URL-encoded cache dirs).
local AVI_COMPONENT = "httpssCssZssZsgithubsDscomsZs80avinsZsWezurrect"
local YED_COMPONENT = "httpssCssZssZsgithubsDscomsZsYedPoolsZsresurrectsDswezterm"
local DEV_COMPONENT = "httpssCssZssZsgithubsDscomsZschrisgvesZsdevsDswezterm"

local function entry(component, dir)
  return { component = component, plugin_dir = dir }
end

local STUBBED = {
  "resurrect.utils",
  "resurrect.state_manager",
  "resurrect.workspace_state",
  "resurrect.window_state",
  "resurrect.tab_state",
  "resurrect.fuzzy_loader",
  "resurrect.process_handlers",
  "resurrect.instance_manager",
  "resurrect.guard_probe",
}

local saved_loaded, saved_wezterm = {}, _G.wezterm
for _, name in ipairs(STUBBED) do
  saved_loaded[name] = package.loaded[name]
end
saved_loaded["wezterm"] = package.loaded["wezterm"]

local chosen_state_dir
local entries = {
  entry(DEV_COMPONENT, "/plugins/dev"),
  entry(YED_COMPONENT, "/plugins/YedPool"),
  entry(AVI_COMPONENT, "/plugins/80avin"),
}

local sep_stub = "/"
package.loaded["resurrect.utils"] = { separator = sep_stub }
package.loaded["resurrect.state_manager"] = {
  change_state_save_dir = function(dir)
    chosen_state_dir = dir
  end,
}
package.loaded["resurrect.workspace_state"] = {}
package.loaded["resurrect.window_state"] = {}
package.loaded["resurrect.tab_state"] = {}
package.loaded["resurrect.fuzzy_loader"] = {}
package.loaded["resurrect.process_handlers"] = {}
package.loaded["resurrect.instance_manager"] = {}
package.loaded["resurrect.guard_probe"] = { announce = function() end }

local wezterm_stub = {
  target_triple = "x86_64-unknown-linux-gnu",
  log_error = function() end,
  log_info = function() end,
  on = function() end,
  plugin = {
    list = function()
      return entries
    end,
    require = function()
      return {}
    end,
  },
}
_G.wezterm = wezterm_stub
package.loaded["wezterm"] = wezterm_stub

local ok, pub = pcall(dofile, "./plugin/init.lua")
if not ok then
  error("loading init.lua with stubs failed: " .. tostring(pub))
end

-- Restore globals before any test runs.
for _, name in ipairs(STUBBED) do
  package.loaded[name] = saved_loaded[name]
end
package.loaded["wezterm"] = saved_loaded["wezterm"]
_G.wezterm = saved_wezterm

describe("init plugin selection", function()
  it("chooses the fork cache over a stale upstream cache at load", function()
    assert.are.equal("/plugins/80avin/state/", chosen_state_dir)
  end)

  it("select prefers the fork cache in either list order", function()
    local avi = entry(AVI_COMPONENT, "/plugins/80avin")
    local yed = entry(YED_COMPONENT, "/plugins/YedPool")
    assert.are.equal("/plugins/80avin", pub._test.select_plugin_path({ avi, yed }))
    assert.are.equal("/plugins/80avin", pub._test.select_plugin_path({ yed, avi }))
  end)

  it("falls back to the upstream cache when the fork is not installed", function()
    local list = {
      entry(DEV_COMPONENT, "/plugins/dev"),
      entry(YED_COMPONENT, "/plugins/YedPool"),
    }
    assert.are.equal("/plugins/YedPool", pub._test.select_plugin_path(list))
  end)

  it("falls back to any resurrect-named cache (other forks, redirected URLs)", function()
    local list = {
      entry(DEV_COMPONENT, "/plugins/dev"),
      entry("httpssCssZssZsgithubsDscomsZssomeonesZsresurrectsDswezterm", "/plugins/someone"),
    }
    assert.are.equal("/plugins/someone", pub._test.select_plugin_path(list))
  end)

  it("matches decoded components too, case-insensitively", function()
    local list = {
      entry("github.com/YedPool/resurrect.wezterm", "/plugins/YedPool"),
      entry("github.com/80avin/Wezurrect", "/plugins/80avin"),
    }
    assert.are.equal("/plugins/80avin", pub._test.select_plugin_path(list))
  end)

  it("returns nil when no resurrect plugin is installed", function()
    assert.is_nil(pub._test.select_plugin_path({ entry(DEV_COMPONENT, "/plugins/dev") }))
    assert.is_nil(pub._test.select_plugin_path({}))
    assert.is_nil(pub._test.select_plugin_path(nil))
  end)

  it("ignores entries without a component or plugin_dir", function()
    local list = {
      { plugin_dir = "/plugins/no-component" },
      { component = AVI_COMPONENT },
      entry(YED_COMPONENT, "/plugins/YedPool"),
    }
    assert.are.equal("/plugins/YedPool", pub._test.select_plugin_path(list))
  end)
end)
