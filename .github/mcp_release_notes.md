Path of MCP 2 is a fork of [Path of Building 2](https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2), the offline build planner for Path of Exile 2. It adds a local MCP server, so that an AI client such as Claude can work on the build you have open: read its stats, search the passive tree, plan your next passive points, equip and craft items, change skills, try a change before making it, compare builds and build trade searches for you to open. Every number comes from Path of Building itself.

## Download

- **Path-of-MCP-2-Setup.exe** installs it next to the official Path of Building, without changing it. Both show the same builds.
- **Path-of-MCP-2-Portable.zip** needs no installing: extract it to a new folder and run `Path of Building-PoE2.exe`.
- **Path-of-MCP-2.mcpb** connects the Claude desktop app. Other clients need no download.

It runs on Windows. The installer is not signed, so Windows may say that it does not know it: click **More info**, then **Run anyway**. The MCP server is off until you turn it on; [the guide](https://github.com/rarepops/path-of-mcp-2/blob/path-of-mcp/docs/mcp.md#turning-it-on) shows how. Both copies update themselves from this repository.

## What's new in 0.28.1-mcp.4

* Find the best set of supports for a skill, using only what your character can carry
* Compare up to 20 items at once on your build, such as ones pasted from the trade site
* Get trade searches as a link that you open yourself: the tools no longer search the trade site or price items, to keep to the game's terms of use

**If you already use Path of MCP 2:** it updates itself; start a new chat in your AI app to see the new tools. Coming from 0.28.1-mcp.1, also renew your AI client's connection once, so that the client stays connected and can start Path of Building. In the Claude desktop app, install the new `Path-of-MCP-2.mcpb` as you did the first time. In Claude Code, run `claude mcp remove path-of-building-poe2`, then use **Copy for Claude Code** in the **Local MCP server** dialog; it needs Node.js 18 or later.

## Credits

Path of Building is the work of the [Path of Building Community](https://github.com/PathOfBuildingCommunity) and its [contributors](https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2/graphs/contributors). The MCP server is the work of [Filipe Cavalcante](https://github.com/filipecavalc). Both are under the MIT licence, and so is Path of MCP 2.

Path of MCP 2 is a separate project, so please report its problems [here](https://github.com/rarepops/path-of-mcp-2/issues) and not to them. This product isn't affiliated with or endorsed by Grinding Gear Games in any way.
