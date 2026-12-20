rex.bind("cmd+]", "client.tab.next")
rex.bind("cmd+[", "client.tab.previous")
rex.bind("shift+cmd+c", "pane.copy")
rex.bind("shift+cmd+v", "pane.paste")
rex.bind("cmd+g", "pane.focus_next")
rex.bind("cmd+f", "pane.split", { direction = "down" })

-- Keep the normal bindings usable on machines without the optional checkout.
local repos = os.getenv("HOME") .. "/Repos"
local module = repos .. "/rex-powertools/powertools.lua"
local file = io.open(module, "r")
if file then
  file:close()
  dofile(module).setup({
    root = repos,
    commands = {
      [repos .. "/homelab"] = {
        { "./homelab", "ps" },
      },
      [repos .. "/dotfiles"] = {
        { "./scripts/doctor", "--repo-only" },
      },
    },
  })
  rex.bind("ctrl+cmd+p", "pt_projects")
  rex.bind("ctrl+cmd+k", "pt_quick")
  rex.bind("ctrl+cmd+a", "pt_agents")
end
