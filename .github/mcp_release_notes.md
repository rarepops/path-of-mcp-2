Path of MCP 2 is a fork of [Path of Building 2](https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2), the offline build planner for Path of Exile 2. It adds a local MCP server, so that an AI client such as Claude can work on the build you have open: read its stats, search the passive tree, plan your next passive points, equip and craft items, change skills, try a change before making it, compare builds and search the trade site. Every number comes from Path of Building itself.

## Download

- **Path-of-MCP-2-Setup.exe** installs it next to the official Path of Building, without changing it. Both show the same builds.
- **Path-of-MCP-2-Portable.zip** needs no installing: extract it to a new folder and run `Path of Building-PoE2.exe`.
- **Path-of-MCP-2.mcpb** connects the Claude desktop app. Other clients need no download.

It runs on Windows. The installer is not signed, so Windows may say that it does not know it: click **More info**, then **Run anyway**. The MCP server is off until you turn it on; [the guide](https://github.com/rarepops/path-of-mcp-2/blob/path-of-mcp/docs/mcp.md#turning-it-on) shows how. Both copies update themselves from this repository.

## What's new in 0.28.1-mcp.2

* Plan your next passive points: the best ones in reach for damage, survival or any other stat
* Ask what to look for in an item slot, and which slot to upgrade first
* Try other gems, skill groups and main skills without changing the build
* Let your AI client start Path of Building when it is closed
* Keep the Claude desktop app and Claude Code connected while Path of Building is closed
* Keep safety copies of the open build in the folder "MCP safety copies" of your builds
* Shorter answers when items and skills change, so an AI client reads less
* Fix crafting with modifiers that have two values, such as "Adds 13 to 22 Physical Damage"
* Fix Trader searches for shields and quarterstaves (Filipe Cavalcante)

**If you already use Path of MCP 2:** it updates itself, but your AI client's connection does not. Renew it once, so that the client stays connected and can start Path of Building. In the Claude desktop app, install the new `Path-of-MCP-2.mcpb` as you did the first time. In Claude Code, run `claude mcp remove path-of-building-poe2`, then use **Copy for Claude Code** in the **Local MCP server** dialog; it needs Node.js 18 or later.

## Credits

Path of Building is the work of the [Path of Building Community](https://github.com/PathOfBuildingCommunity) and its [contributors](https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2/graphs/contributors). The MCP server is the work of [Filipe Cavalcante](https://github.com/filipecavalc). Both are under the MIT licence, and so is Path of MCP 2.

Path of MCP 2 is a separate project, so please report its problems [here](https://github.com/rarepops/path-of-mcp-2/issues) and not to them. This product isn't affiliated with or endorsed by Grinding Gear Games in any way.
