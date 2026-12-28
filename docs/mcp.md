# Local MCP server

Path of MCP 2 is a fork of [Path of Building 2](https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2). It
can run a small [Model Context Protocol](https://modelcontextprotocol.io) (MCP) server,
so MCP clients on the same computer can read and change the build open in the window: its stats, its notes, opening,
saving, sharing and managing builds, exporting them to the in-game build planner, the level, class and ascendancy,
loadouts, the Configuration, Skills (with the spectre and beast libraries), Items (with crafting) and Tree tabs, the Party
tab, comparing builds, importing your characters, what a change would do before making it, the Calcs tab, and the Items
tab's Trader (trade searches for you to open). It also offers prompts for common jobs (analysing the build, finding
upgrades, setting up a party). Every number comes from Path of Building's own calculations, and every change shows in the
window as if it had been made by hand.

The server is **off by default**.

## Running Path of MCP 2

1. Download `Path-of-MCP-2-Setup.exe` from the
   [latest release](https://github.com/rarepops/path-of-mcp-2/releases/latest) and run it. It installs for your Windows
   user only, with no administrator rights needed. It is not signed, so Windows may say that it does not know it: click
   **More info**, then **Run anyway**.
2. Start **Path of MCP 2** from the Start menu or the desktop. Its window says Path of Building, which it still is, with
   the server added.
3. Turn the server on as described below.

It installs next to the official Path of Building (PoE2), if you have it, and does not change it: its own folder
(`%APPDATA%\Path of MCP 2`), its own shortcuts and its own entry in *Installed apps*, where you can uninstall it. Both
show the same builds (`Documents\Path of Building (PoE2)\Builds`). This one keeps its settings, the server's included, in
`Settings-MCP.xml` beside the official `Settings.xml`, because the official app rewrites `Settings.xml` without them. On
its first start it copies the official settings, so it starts with your options and Path of Exile login. Uninstalling it
leaves your builds and settings.
[Filipe Cavalcante's version](https://github.com/filipecavalc/PathOfBuilding-PoE2-mcp), if you have that installed, uses
the same `Settings-MCP.xml`, so your AI client works with either; run only one of them at a time.

**Without installing.** Download `Path-of-MCP-2-Portable.zip` instead, extract it to a new, empty folder (not over
another Path of Building) and run `Path of Building-PoE2.exe`. That folder is self-contained: its builds and settings
stay in it. To use your usual builds folder, set it in **Options** → *Build save path*.

Both update themselves from this repository, the same way the official one does: Path of Building checks on start and
shows *Update Ready* at the bottom left. New official versions reach them once they are merged here and released.

**From the repository.** It also runs from a copy of the repository, on Windows, with nothing to build: get one with
`git clone --depth 1 https://github.com/rarepops/path-of-mcp-2` and start
`runtime\Path{space}of{space}Building-PoE2.exe` in it (the braces are part of the name). Its builds and settings stay in
the copy's own `src` folder (`src\Builds` and `src\Settings.xml`). It runs in Dev Mode, which **saves the open build to
its file when the build is closed or replaced**, so use copies of your builds there, never your real builds folder. It
does not update itself: run `git pull` in the copy.

### On Linux

It runs through [Wine](https://www.winehq.org), as the official one does. Tried on 2026-12-28 with Ubuntu 24.04 and its
own packages (Wine 9.0, Node.js 18): the window, the tools, Claude Code's connector and an update work as on Windows.

1. Install Wine and Node.js, on Ubuntu with `sudo apt install wine nodejs`. Wine then says that `wine32` is missing: it
   is not needed.
2. Extract `Path-of-MCP-2-Portable.zip` to a new folder, say `~/path-of-mcp-2`, and start it there with
   `wine "Path of Building-PoE2.exe"`.
3. Turn the server on as described below.
4. Connect your AI app as on Windows. **Copy for Claude Code** gives the connector's path as Linux has it, but not for a
   copy on Wine's own drive `C:`: put the path of its `Modules/McpConnector.js` in the line yourself then.

The extension for the Claude desktop app and the `app_start` tool are for Windows only. Not tried on Linux: the installer,
and signing in to Path of Exile.

## Turning it on

1. Open **Options** (bottom left) and, under *Application options*, click **Configure...** next to *Local MCP server*.
2. Tick **Enable MCP server**, keep the port (49291) or choose another (1024 to 65535), and click **Save**. The status
   line shows `Listening on http://127.0.0.1:49291/mcp`.
3. Connect your MCP client: the Claude desktop app with the extension below, ChatGPT and Codex with **Copy for ChatGPT**,
   Claude Code with **Copy for Claude Code**, or another client with **Copy client configuration**.

### Claude desktop app

The Claude desktop app runs a local server through an extension, so there is nothing to copy or type:

1. Download `Path-of-MCP-2.mcpb` from the
   [latest release](https://github.com/rarepops/path-of-mcp-2/releases/latest).
2. In the Claude desktop app, open **Settings** → **Desktop app**, and click **Manage** next to **Extensions**.
3. Drag the file onto that page, then click **Install**. Leave its settings empty.

The extension finds the server's port and token in the installed version's settings file by itself, and reads them again
for every message: a new token, another port, or Path of Building started after Claude needs nothing more. For a portable
copy, choose its `Settings.xml` in the extension's settings (**Configure**), and `src\Settings.xml` for a copy of the
repository. Path of Building must be open with the server on when you use it; otherwise Claude is told how to turn it on.
The extension stays connected while Path of Building is closed, and Claude can start it (see
[Starting Path of Building](#starting-path-of-building)). The web version (claude.ai) cannot reach a server on your
computer, so use the desktop app.

### Claude Code

Claude Code can run the connector that comes with Path of MCP 2, so there is no token to copy. It needs
[Node.js](https://nodejs.org) 18 or later.

1. In the **Local MCP server** dialog, click **Copy for Claude Code**.
2. Paste the line in a terminal and run it. If you added this server to Claude Code before, remove that one first:
   `claude mcp remove path-of-building-poe2`.
3. Start a new Claude Code session.

The connector reads the port and token from Path of Building's settings file for every message, so a new token or port
needs nothing more. While Path of Building is closed, Claude Code stays connected, and Claude can start it (see
[Starting Path of Building](#starting-path-of-building)) or asks you to.

Without Node.js, add the server over HTTP instead. Claude Code then needs `/mcp` to reconnect when Path of Building was
closed:

```
claude mcp add --transport http path-of-building-poe2 http://127.0.0.1:49291/mcp --header "Authorization: Bearer <token>"
```

### ChatGPT and Codex

The ChatGPT desktop app and Codex share one list of servers. All they need is this server's address with the token in it.

1. In the **Local MCP server** dialog, click **Copy for ChatGPT**.
2. In the ChatGPT desktop app, open **Settings** → **MCP servers** and click **Add server**. Name it
   `path-of-building-poe2`, choose **Streamable HTTP** and paste the address. Save it, then click **Restart**.
   For Codex in a terminal, run `codex mcp add path-of-building-poe2 --url "<the address>"`.
3. Type `/mcp` in a new chat to see whether it is connected.

Open Path of Building before you begin a chat: a chat begun without it does not find it later, but a new one does. Once a
chat has found it, you can close Path of Building and open it again. After **New token**, or with another port, copy the
address again. Do not post it anywhere: a program on your computer that has it can change your build.

They can also run the connector, as Claude Code does. It needs [Node.js](https://nodejs.org) 18 or later. Once it has met
Path of Building, it does not matter which of the two you start first, and the AI can start Path of Building itself (see
[Starting Path of Building](#starting-path-of-building)). Choose **STDIO**, with `node` and the path of
`Modules/McpConnector.js` as its command, or run the line **Copy for Claude Code** gives with `codex mcp add` in the place
of `claude mcp add --scope user`.

Tried on 2026-12-28 with Codex 0.180.0, both ways; a user reports that ChatGPT works.
[OpenAI's page](https://learn.chatgpt.com/docs/extend/mcp) has more. As with Claude, use the app: ChatGPT in the browser
cannot reach a server on your computer by itself.

### Starting Path of Building

On Windows, the connector (the desktop app's extension, and Claude Code with **Copy for Claude Code**) has a tool of its
own, `app_start`. It starts Path of Building when it is closed, as if you had opened it, and waits up to a minute until its
server answers. It does nothing when Path of Building is open, and Path of Building stays open when your AI client closes.
The program says where it is. It saves the folder of its `.exe` in the settings file beside the port and token, so the
tool appears once this version has saved its settings: when you click **Save** in the **Local MCP server** dialog, or when
it closes. The connector starts only `Path of Building-PoE2.exe`, or `Path{space}of{space}Building-PoE2.exe` in a copy of
the repository, from that folder. There is no `app_start` when a token or port is given in the extension's settings (or in
`POB_MCP_TOKEN` or `POB_MCP_PORT`), as the settings file found may then be another copy's. Clients that connect over HTTP
do not have this tool.

### Other clients

**Copy client configuration** gives the setup for clients that connect over HTTP. It looks like this:

```json
{
  "mcpServers": {
    "path-of-building-poe2": {
      "type": "http",
      "url": "http://127.0.0.1:49291/mcp",
      "headers": { "Authorization": "Bearer <token>" }
    }
  }
}
```

Any client that speaks the *Streamable HTTP* transport can connect. One that takes an address and no headers gets the
address **Copy for ChatGPT** gives, with the token at its end: `http://127.0.0.1:49291/mcp/<token>`. Path of Building must
be running for the client to reach it; the server stops when Path of Building closes. The same dialog lists the most
recent requests, so you can see what a client did.

## Safety

- The server listens on `127.0.0.1` only, so other computers cannot reach it.
- Every request must carry the token shown in the dialog, in its `Authorization` header or at the end of its address
  (stored in the settings file: `Settings-MCP.xml` in the installed version, `Settings.xml` otherwise). **New token** makes
  the old one stop working. Requests addressed to another host, or with a foreign `Origin` header, are refused, so web pages cannot use the
  server.
- Nothing replaces the open build while it has unsaved changes, unless the client explicitly asks to discard them; clients
  are told to do that only when you agree. A build that cannot be opened leaves the open one as it was.
- Tools that change the build are refused while you have a dialog open in Path of Building. Changes mark the build as
  unsaved, so Path of Building asks before closing it. The server never saves your build on its own: build files are written
  only by `build_save`, `build_export_planner` (the game's BuildPlanner folder) and `builds_manage`, and none of them
  replaces an existing file unless told to; deleting a build or folder needs your agreement.
- While it is on, the server keeps safety copies of the open build, in the folder `MCP safety copies` of your builds folder:
  before a tool changes the build (at most one every 5 minutes), before a tool replaces unsaved changes with another build,
  and every 5 minutes while there are unsaved changes, your own included. The newest 20 of each build stay. To go back, ask
  your client: the copy opens under the build's own name as unsaved changes, so the file changes only when you save, and
  what the file has is copied first. A copy opened from the build list is a build of its own. Save over a copy or rename it,
  and it is yours: the server never deletes it.
- Build links are downloaded by Path of Building itself. A build is uploaded only by `build_upload`, which is refused
  unless you agreed.
- No tool sends anything to the Path of Exile trade site. `trade_query` makes a search and gives its link, and you open it
  in your own browser and login: Grinding Gear Games' terms of use forbid automated software on its website, and breaking
  them can end your account ([the decision](adr/0003-the-user-opens-trade-searches.md)). The Items tab's own Trader still
  searches when you click in it.

## Tools

The tools of Path of Building's server. The connector adds one of its own, `app_start` (see
[Starting Path of Building](#starting-path-of-building)).

| Tool | What it does |
|---|---|
| `app_status` | Version, what is open, unsaved changes, dialogs, whether Path of Building is logged in to Path of Exile (never the login itself) |
| `builds_list` | Saved builds and folders, with Path of Building's search and sort; the safety copies in their own folder |
| `build_open` | Open a saved build, a safety copy, a build code, a build link (pobb.in, poe.ninja, Maxroll) or a new build |
| `build_save` | Save, or save under a new name |
| `build_export` | The build's share code, or its XML in pages |
| `build_export_planner` | Write the build as a `.build` file for the in-game build planner (one tree, skill set and item set, or one file per loadout), as Import/Export's export does |
| `build_import_planner` | List the `.build` files of the in-game build planner, and add one's passive tree or skills to the build as a new tree or skill set, as Import/Export's *Import Tree* and *Import Skills* do |
| `builds_manage` | The build list's New Folder, Copy, Rename, Move and Delete; delete only when you agreed |
| `build_upload` | Upload the build to pobb.in, Maxroll, poe.ninja or poe2db.tw as Import/Export's Share does, and return the link; only when you agreed |
| `build_notes` | A build's notes: the open build, a saved build, a code or a link, without opening it |
| `build_stats` | The side bar as shown (Spirit and Deflection included), Path of Building's warnings, raw output values |
| `build_edit` | Level and level mode, class and ascendancy, notes |
| `loadouts_get` | The loadouts the top bar's Loadouts dropdown lists, each with the tree, item set, skill set and configuration set it switches to; the active loadout and the active tree and sets; the trees and sets in no loadout |
| `loadouts_set` | Switch loadouts as the dropdown does (with the side bar stats that moved); create, copy, rename and delete loadouts and make one from four chosen sets, as the Manage dialog does; sync the list |
| `skills_get` | Skill groups and their gems in the active skill set, as the Skills tab shows them (weapon sets, groups Path of Building adds itself, why a gem does nothing), the skill sets, the main skill as the side bar shows it, and the limits Path of Building only warns about; one group's tooltip text on request; how many more supports of each attribute the character can take |
| `skills_set` | Add, edit (label, enabled, Full DPS, weapon sets, position) and delete skill groups; add, edit and delete their gems; pick the main skill as the side bar does; switch, create, copy, rename and delete skill sets; set, group and gem changes are all checked before any is made; what the game would not allow afterwards is said (`blocked`, `alreadyBlocked`) |
| `skills_rank_supports` | The gems that would most improve a skill group, as the gem selector's Sort by DPS works them out, by any of its stats; spread over frames so the window keeps responding; each with its attribute, and why it cannot be added (`blocked`), those that can first; a skill with 5 supports needs the one to replace |
| `skills_best_supports` | The best set of supports for a skill, by one stat, among those the character can use: what each adds, what goes, what the skill then costs and the changes as `simulate` and `skills_set` take them; it changes nothing; spread over frames so the window keeps responding |
| `skills_minions` | The spectre and beast libraries (*Manage Spectres...* / *Manage Beasts...*): list the build's spectres and beasts; search the monsters a library offers with its filters (search text in names or skills, monster types, Show All, sort) and what it shows per monster (its tooltip and the stats panel at a gem level); add and remove monsters as the dialog's buttons and Save do |
| `config_get` | Configuration options that differ from their default, a search, or every option; whether the window shows each one for this build; configuration sets and custom modifier groups |
| `config_set` | Change Configuration options, by var or label, or put them back to their default; wrong values are rejected one by one, with the reason. Switch, create, copy, rename and delete configuration sets. Add, edit, enable or disable, rename and delete custom modifier groups, with the lines Path of Building does not recognise |
| `items_get` | The Items tab as it shows in the active item set: each slot's item (sockets, runes, mod lines as the tooltip shows them, flasks and charms on or off, the charms past the belt's limit), the empty slots, both weapon sets, the character's rune slots, the item sets, and the build's other items in pages; on request one item's text, its variant dropdowns, or its tooltip with what equipping it changes; crafted, desecrated and fractured lines marked, and the free prefixes and suffixes of magic and rare items |
| `items_set` | Add, equip, unequip, edit (runes, sockets, quality, variants, catalyst, or a whole new text) and delete items, turn flasks and charms on or off, choose the character's runes; switch, create, copy, rename and delete item sets; show Weapon Set I or II; every change is checked before any is made; what the game would not allow afterwards is said (`blocked`, `alreadyBlocked`) |
| `items_db_search` | Path of Building's uniques or rare templates with the Items tab's list filters, sorted by name or by a stat as the list's Sort by works it out (spread over frames so the window keeps responding); one item's text or variant dropdowns; each item says what level and attributes the character lacks for it |
| `items_craft` | The Items tab's crafting, returning the item's text with nothing in the build changed: *Craft item...*'s base types and bases, a new item of a base; a crafted item's prefix and suffix dropdowns by tier and roll; *Add modifier...* (Prefix, Suffix, Essence, Desecrated, Rune-Influenced, Emotion, a custom line); *Anoint...*; from item text or a slot's item, each option list in pages and sorted by a stat as the dialogs' Sort by does (spread over frames so the window keeps responding); what the game would not allow is said (`blocked`), and those options come last |
| `items_wishlist` | What to look for in a slot, and which slot to upgrade first: the rare item whose modifiers gain the most on the goals (the Trader's stat weights), with what the build has and needs priced in; what each modifier gives, the next best ones and the best rolls, for one slot or every gear slot and jewel socket; nothing in the build changes |
| `tree_get` | The active passive tree as the Tree tab shows it: class, ascendancy and version, the top bar's point counter (passives, Weapon Set 1 and 2, and 3 when the build has it, ascendancy) with Path of Building's point warnings, keystones, notables, ascendancy passives, quest rewards, the passives in each weapon set, the attribute nodes by the attribute chosen, the choice made on passives with choices, the allocated jewel sockets with their jewel, the passives items grant (anoints and other "Allocates" lines, with the item and slot), and the tree list; every allocated passive in pages on request |
| `tree_search` | The Tree tab's search, without touching its search box: each passive's stats, whether it is allocated and in which weapon set, the points needed to reach it, the attributes an attribute node offers, the choices a passive with choices offers and the one made |
| `tree_set` | Allocate and remove passives as clicks do, in the main tree or a weapon set, with the attribute of attribute nodes and the choice of passives with choices; change an allocated attribute node's attribute or a passive's choice; switch, create, copy, rename, delete and convert trees; every change is checked before any is made |
| `tree_node_power` | The Tree tab's Power Report for a stat: what each passive would give, or what removing it would cost, per point and with the points needed (spread over frames so the window keeps responding) |
| `tree_plan` | The best way to spend the next passive points on the goals (the Trader's stat weights): the passives in the order to take them, in steps with what each adds, ready for `simulate` and `tree_set`; nothing changes |
| `compare_get` | The Compare tab: the builds compared with the open one, their sets and main skill, and the Summary's stats; on request the tree, items (one slot's mod lines marked as the expanded view marks them), skills, calcs and configuration as the tab compares them |
| `compare_set` | Add a build to compare (a code, a link, a saved build or a copy of the open build), remove one, pick the one shown and its tree, item, skill and configuration sets and main skill |
| `compare_copy` | Copy a compared build's tree, one of its items (or equip it) or its configuration into the open build, as the tab's buttons do |
| `compare_power` | The Compare tab's Power Report: how much each passive, item, skill group, support and option the compared build has would change a metric of the open build (spread over frames) |
| `party_get` | The Party tab: for each destination (party member stats, auras, curses, warcries, links, enemy conditions and modifiers) the lines in its box and what is in effect, each aura, curse, warcry and link with its effect; whether anything is in effect; boxes with text that is not in effect, and effects still on with their box empty; whether the open build has Export Support on and what it then exports; box text on request |
| `party_set` | Import a party member's build (a code, a link or a saved build exported with Export Support) into a destination, replacing or appending; clear a destination; replace a box's text; Disable Party Effects and Rebuild All; turn the open build's Export Support on or off |
| `import_character` | List the characters of the Path of Exile account Path of Building is signed in to, and import one into the open build through the Import/Export tab |
| `simulate` | What a change would do, without making it: one item in a slot (or a slot emptied) or one character rune, flasks and charms turned on or off, passives removed and allocated, gems and skill groups, Configuration options; measured by the main skill or another one; the side bar stats that change, as Path of Building's tooltips word them, what the game would not allow afterwards (`blocked`, `alreadyBlocked`), and raw numbers before and after |
| `items_compare` | Compares up to 20 items for the build (pasted, written by hand, in the build, uniques, rare templates), each in the slot given or in the best of those that take it, and lists them best first: how far each moves the goals (the Trader's stat weights), the side bar stats that change, what the build would lose, and what the game would not allow (`blocked`), those last; nothing in the build changes |
| `calcs_breakdown` | The Calcs tab's cells with the values it shows, for the skill, mode and actor it details or another chosen for the call; one cell's breakdown, as hovering it shows it (the formula's lines, the tables of modifiers with their source, items, damage types) |
| `trade_query` | The weighted trade search the Items tab's Trader ("Find best") builds for a slot, a jewel socket or one of its unique rows, with the Query Options dialog's choices and the stat weights: the query, the weighted stats in readable form and the link for you to open on the trade site (spread over frames so the window keeps responding) |

The build file tools work through Path of Building's own paths: `build_export_planner` and `build_import_planner` through
the Import/Export tab's *Export Selected Sets*, *Import Tree* and *Import Skills* (and the listing its *Refresh* uses) in its
*In-game build planner* section (`Modules/BuildExportPoE2`), `builds_manage` does what the build list's buttons do
(New Folder, Copy, Rename, Delete, and moving by drag or Ctrl+X / Ctrl+V: the same file operations; folders through
Path of Building's own CopyFolder and MoveFolder), and `build_upload` through the tab's *Share*.

- `build_export_planner` writes one passive tree, one skill set and one item set, or with `all_loadouts` one file per
  loadout of the Loadouts dropdown, to the folder of the tab's save location (by default the game's
  `Documents/My Games/Path of Exile 2/BuildPlanner`), named as the tab names them (the build name and the tree version,
  and the loadout). Without a tree, skill set or item set it exports the active ones (what the side bar calculates),
  not the tab's dropdowns, which go back to the first of each whenever the sets change. The name is the tab's Build
  name box, or the build's own name when the box is empty; author, description and *Generated text for empty item
  notes* are the tab's unless given. The tab itself is left as it is, and the build is not changed. Every file is
  checked before any is written: an existing file is not replaced unless `overwrite` (the tab asks first too), and two
  loadouts that would write the same file are refused. When only some loadouts' files can be written, the result lists
  the loadouts and files written and, in `failed`, each file not written with why. The format holds the passives (with weapon sets and passive
  notes), the ascendancy, each skill group's chosen active skill and supports, and a note per item slot; it leaves out
  the configuration, the level, the main skill, jewels, the choice made on passives with choices, the attribute chosen
  on attribute passives (but as the note `Allocate Strength` on one without a note of its own), and gem levels and
  quality (only as note text); the result says so. Path of Building's export stops with an error on a gem it does not
  know (old builds keep gems since renamed), so such a skill set is refused, naming the gems. Measured: about 600 bytes,
  6.4 KB for a build with 50 loadouts.
- `build_import_planner` lists the `.build` files the tab's list shows after *Refresh*: those in the folder of its save
  location; the tab's own list is left as it is, as its Import buttons leave it. From one of them, `tree` adds its passive tree as a new tree titled with the file's build name and makes it
  active, and `skills` adds its skills as a new skill set and makes it active, as the tab's buttons do; the file is read
  first, so one Path of Building cannot read changes nothing. As in the window, the class comes from the file's
  ascendancy, or is guessed from the passives (the active tree's class first); unknown passives and those that do not
  connect to the class start are skipped; only what is still planned at the plan's highest level is taken; attribute
  passives take the attribute their note recommends, or Strength; gems get the Skills tab's default level and quality,
  and unknown gems are skipped. The file has no items, configuration or choices on passives with choices: quest rewards
  with a choice come in without one (`tree_get` marks them `noChoice`; give it with `tree_set`). The result has Path of
  Building's warnings about what it skipped. As in the window, the new skill set adds a step to the Skills tab's undo
  (Ctrl+Z), and the new tree, as other tree list changes, has no undo. The files come 50 at a time (up to 100).
  Measured: with names as long as a file name can be, 12.7 KB for 50 files and 25.3 KB for 100; a real build's tree and
  skills, 1.1 KB.
- `builds_manage` takes paths as `builds_list` returns them and keeps them inside the builds folder (no `..`, `./`, drive or
  wildcards); names lose the characters a file name cannot have, as the list's name boxes do. Nothing replaces an
  existing build or folder (where the list's paste would add "[2]" to the name, the tool refuses instead), and a folder
  cannot be copied or moved into itself. A folder copy or move that fails partway says so: part of it may already be
  in the new place, to check with `builds_list`. Delete removes for good, as in Path of Building (no undo or recycle bin): it is
  refused unless `user_agreed: true`, which clients are told to pass only when you agreed; a folder that is not empty is
  listed in the refusal and deleted with all it holds. The open build's own file, or a folder holding it, is not renamed,
  moved or deleted (the build list only does that with no build open, and the build would go on saving to its old
  file); copying it copies its saved file, and the result says when its unsaved changes are not in the copy. When the
  build list is showing, it is refreshed. Measured: about 100 bytes; deleting a folder lists at most 50 of the entries
  it held.
- `build_upload` uploads the open build's share code (unsaved changes included) with Path of Building's own upload
  (`buildSites.UploadBuild`, in the background), to pobb.in unless another site is named. It publishes the build: anyone
  with the link can see it, and it cannot be taken down from Path of Building. It is refused unless `user_agreed: true`,
  which clients are told to pass only when you agreed. It answers when the site does (at most 60 seconds); a refusal
  says what the site answered. Measured: about 50 bytes.

The Loadouts tools work through the top bar's Loadouts dropdown and its Manage dialog (its list, its New, Rename, Copy,
Delete and New/Copy Custom buttons and their name boxes, the dropdown's Sync), so every change shows in the window and
marks the build unsaved. Path of Building does not store loadouts: the dropdown lists each tree whose title an item set,
a skill set and a configuration set share (a kind with only one set goes with every tree), and each `{tag}` that a tree's
and the sets' titles share ("tagged" loadouts, which the Manage dialog does not list). A tree of an older version is listed
with that version, `[0_5] Leveling`; its sets have the title alone, and go with the newer tree when there is one with the
same title. Loadout changes have no undo, as in the window; a single tree or set is changed with the Tree, Items, Skills and
Configuration tools.

- The active loadout is the one whose tree and sets are all active; when the active ones are not one loadout's, there is
  none, and `loadouts_get` still gives the active tree and sets. It also lists the trees and sets no loadout uses (at most
  30 of each kind, counting the others).
- `new` makes an empty tree, item set, skill set and configuration set with the name as title; `copy` copies a loadout's
  four; `custom` copies a chosen tree and sets (by index, id or title), with a new empty one for each kind not chosen. The
  new loadout becomes the active one. `rename` retitles the tree and sets, a kind's only set too; `delete` removes them
  except a kind's only set, answers the window's confirmation, and switches to the loadout before it.
- Names are checked as the dialog's name box checks them: not blank, at most 100 bytes, and not the title of a tree. A
  `{tag}` in the name makes a tagged loadout. Rename, copy and delete take only the loadouts the Manage dialog lists;
  delete needs another listed loadout. Everything is checked before anything changes.
- A copy can take other loadouts apart (copying a kind's only set means it no longer goes with every tree); the result
  names them.
- Measured: the Grim Pillars build, 0.5 KB; switching loadouts there, 1.9 KB in 0.13 s; 62 loadouts with titles of about
  45 characters, a 50-loadout page 22.8 KB.

The Skills tools work on the active skill set, through the Skills tab's own controls (the group list, the group's and
each gem slot's controls, the side bar's main skill lists, the set selector and the Manage dialog), so every change shows
in the window and marks the build unsaved. Group, gem and skill set changes can be undone with Ctrl+Z in the Skills tab, as
changes made by hand; the main skill, as in the side bar, has no undo.

- Gem names go through the gem selector's own search (exact names, and abbreviations), among the gems it offers; an
  ambiguous or unknown name is refused with close names.
- What the window does not allow is refused: deleting a group Path of Building adds itself (from an item, a passive or the
  default attack) or changing its first gem, the weapon sets of a group that follows its weapon. Where Path of Building puts
  a group in other weapon sets than asked (a skill that reserves Spirit goes in every set), the result says so. Weapon
  set 3 is there only when the build has "Gain an additional Weapon Set", as the window shows its checkbox.
- Limits Path of Building only warns about (more than 5 supports in a group, lineage supports, more skill groups than
  allowed) are allowed, as in the window, and listed in the result, under `blocked` too (see [What the game does not
  allow](#what-the-game-does-not-allow)).
- The set action and every group and gem change are checked before any is made. The main skill choices follow each other
  (each list depends on the ones above it), so they are made one by one and put back if one is not offered. In a call that
  also changes skill sets or groups, only the main group can be chosen, by its position.
- `skills_set` answers with what changed, not with the whole tab: each new or changed group whole, one that only moved by
  its new position and label, the labels of deleted ones, the main skill when it was chosen or changed, and the side bar
  stats that moved. `skills_get` reads the rest. Measured on the Grim Pillars build: 0.3 to 0.9 KB, the whole tab 4.6 KB.
- `skills_rank_supports` calculates the build once per candidate (100 to 300 of them), a few per frame, so the window keeps
  responding; it takes a few seconds. If the build changes meanwhile, it stops and says to run it again. It leaves the
  build as it was. A candidate the game would not allow says why (`blocked`): no room for its attribute, Spirit or a
  level the character lacks, a support of its category in the skill already, or a lineage support in use as often as it
  may be. Those come last. A skill with 5 supports is ranked only with `gem`, the support to replace.

`skills_best_supports` finds the set of supports that gives the most of one stat for a skill, measured by the skill's
own numbers, also when it is not the main skill. It looks at every support on the bare skill and keeps what helps, the
best of each category; builds a set from those and changes it place by place; then looks again beside the set found,
since some supports pay only beside another (Escalating Poison beside Poison III). It also starts from the supports the
skill has, so the answer is never worse than they are, and one of them stays where new ones would add less than 1%
(`instead` names the new one). It keeps to what the game allows (attributes, level, categories, lineage supports in use,
Spirit) and to a cost the skill can pay, and takes lineage supports only when asked. It does not know how many support
sockets a gem has (`count` says), Path of Building counts conditions and prices in a support's text as met (Concoct's
flask charges), and it weighs `stat` only, not what else a support is good for. Measured on 25 skills of two builds: 0.2
to 4 s of calculation, 26 s by Full DPS with three skills counted.

`skills_minions` opens the spectre or beast library as the *Manage Spectres...* and *Manage Beasts...* buttons do, works its
controls (search box and mode, monster type check boxes, Show All, sort dropdown, Gem Level box, Add, Remove, Save) and
closes it again; the result is what the dialog shows. By default a search lists, as the dialog does, only the monsters Path
of Building recommends (35 spectres, 40 beasts); `showAll` lists every one it offers (617 spectres; the beast library
offers 191 beasts). Each monster comes with its row's tooltip (reservations, category, multipliers, resistances, base
damage, speeds, skills, spawn areas) and the stats panel's life, energy shield, armour, evasion and block at the Gem Level
box's level (default 20). `add` and `remove` act on the dialog's copy of the library and click Save only once every monster
is found, so an unknown monster, one already in the library or one not in it refuses the whole call before anything
changes. `add` finds every monster the library offers, recommended or not. Monsters are named by name or by id: 51 names
are shared by several monsters, and those are refused with their ids (and category and spawn area, to tell them apart).
The main skill's minion is left as Path of Building leaves it; pick one with `skills_set` `mainSkill.minion`. Measured: a
monster is 0.35 to 0.8 KB, a page of 20 at most 12.7 KB, of 50 at most 34 KB (40 KB limit).

The Configuration tools work on the active configuration set, through the tab's own controls, so every change shows in the
tab and marks the build unsaved. Option and custom modifier changes can be undone with Ctrl+Z in that tab, as changes made
by hand; as in the window, its undo does not bring back a deleted configuration set.

- `config_set` takes values as the window does: true or false for checkboxes, numbers as the box takes them (whole numbers
  except a few options; some cannot be negative; at most 7 characters) and list entries by the label shown. Each wrong
  value is refused with the reason (and the list's choices) while the others still apply. Setting an option to the value
  it already has, the one Path of Building fills in by itself included, leaves the build as it was. At most 100 options
  per call.
- An option the build does not use can still be set; the result says so, as the window shows it in red (or hides it).
- The set action and every custom modifier change are checked before anything changes: a set or group that does not
  exist, a blank or too long set title (100 bytes, as the Manage dialog's box) or a missing text refuses the whole
  call. The last configuration set cannot be deleted.
- A set's custom modifier groups may take at most 5000 bytes of a result (titles, text and the lines Path of Building
  does not recognise, which are listed); a change past that is refused unless it shrinks them. Real builds were
  measured at about 150 bytes.

The Items tools work on the active item set, through the Items tab's own paths (the slots' lists and check boxes, the
editor and its Save, the item list's Delete, the set selector and the Manage dialog, the Weapon Set buttons, the character
rune lists), so every change shows in the window and marks the build unsaved. Each change can be undone with Ctrl+Z in the
Items tab, one at a time, as changes made by hand.

- A new item's text, or a unique or rare template from the lists, goes through what pasting or a double click does: an
  unknown base is refused, quality is normalised, and the anoint and runes of the item in the slot are copied (the result
  says what; `copyAugments: false` keeps the item's own). Variants are chosen by the editor's dropdowns, which `items_get`
  and `items_db_search` list.
- Only slots the window shows and lets the item into are used: Ring 3 without the extra ring slot, a jewel socket whose
  passive or item is not there, another weapon set, or a slot that does not take the item is refused, naming the slots it
  goes in. Equipping without a slot takes the first empty one that fits, outside the passive tree. Requirements the build
  does not meet are allowed, as in the window, and listed under `blocked` with what else the game would not allow.
- Edits go through the editor's own controls, only where the editor shows them for that item (the runes its sockets offer,
  a catalyst only on amulets, rings and jewels with crafted or tagged mods); a whole new text replaces the item and keeps its id and slots. An edited
  item changes in every item set that uses it, as Save does, and the result names them. The item the user has open in the
  editor is put back afterwards, and editing that same item is refused.
- Deleting an item is the item list's Delete: it leaves every item set and passive tree; as the window does, the sockets a
  jewel was in are taken back in the other passive trees, not in the active one. The result says where it was used.
- The set action runs first, then the weapon set, then the item changes, in the set left active; all are checked before
  anything changes. Ring 3 and the character's rune slots show only as the calculation finds them, so a call that changes
  the active set, the weapon set or the items before them leaves them to a second call. Path of Building calculates with
  the main skill's weapon set: switching Weapon Set I, II or III moves the stats when the main skill is in that set too.
  Weapon Set III, its button and its slots are there only when the build has "Gain an additional Weapon Set".
- `items_set` answers with what changed, not with the whole tab: each slot that holds something else or is in another state
  (a new or edited item whole, one the build had before by id and name, a slot left empty as such), the new and edited
  items in no slot, and the side bar stats that moved. `items_get` reads the rest. Measured on the Grim Pillars build:
  0.7 KB for one item, the whole tab 8.3 KB.
- `items_get` ends a line the calculation leaves out with "(disabled)" or "(not supported by Path of Building)".
- An item's tooltip (`items_get` `tooltip`) is Path of Building's own, with the stat differences on even when the window has
  them off, and each comparison it makes (one full calculation per slot, at most about 0.1 s on real builds); the build is
  left as it was. The skill an item grants has no tooltip of its own there, as without Shift.
- `items_db_search` uses a list of its own, so the Items tab's lists keep the user's filters. Sorting by a stat calculates
  the build with each item in every slot it fits, a few items per frame: about 2 seconds of calculation for all the
  uniques on real builds, under one for one slot's, longer in the window. One sort runs at a time; if the build changes
  meanwhile, it stops and says to run it again. The values it writes on the shared database items are put back.

`items_craft` runs the Items tab's own crafting (*Craft item...*, the crafted item's prefix and suffix dropdowns and roll
sliders, *Add modifier...*, *Anoint...*) on a stand-in for the tab, so the item open in the editor, its dropdowns and the
choices the dialogs remember are left as they are, and the dialogs it opens are closed again. It only returns item text:
nothing in the build or the Items tab changes. Try the item with `simulate` and equip it with `items_set` (`text`).

- An action starts from an item's text (as `create` or a previous call returns it, or copied from the game) or from the
  item in a slot of the open build; with a slot the item is compared in that slot, otherwise where Path of Building
  compares it (where an item from the build is equipped, else its first slot).
- `create` makes the item as *Craft item...* does: magic and rare items are crafted items, with prefix and suffix
  dropdowns; flasks and charms are magic at most; a unique or relic comes without modifiers (the window opens its text
  editor for them). `affix` chooses a prefix or suffix of a crafted item as its dropdown and roll slider do: the options
  are the dropdown's (a modifier group another prefix or suffix already has is not offered), by label or mod id, `tier` 1
  the best, `roll` 0 to 1. A modifier with two values ("Adds # to # Physical Damage") rolls both there; where an item's
  values were rolled apart in the window, its `roll` is the list of them. `modifier` offers the sources *Add modifier...*
  offers for the item (Prefix and Suffix only for
  items that are not crafted, Essence, Desecrated and Rune-Influenced where the base has them, Emotion for jewels, Custom).
  `anoint` takes a notable of the anoint list, in the anoint slots the editor shows (*Anoint 2...* to *4...* only where the
  item allows them and the one before is taken), or removes one; it says when the notable is already allocated or anointed.
- What the game would not allow is under `blocked`, at the top for what holds whatever is chosen and on each option it
  holds for; those come last. The item is made all the same, as the window makes it, with what is wrong with it. A line
  added from an essence is marked as a crafted modifier, and a Lesser, plain or Greater essence turns a magic item rare.
  An option that would take a modifier off first (a Perfect or corrupted essence, desecrating a full item) says so.
- An unknown base, item, slot, source, modifier or notable is refused with close names; a slot that does not take the item
  is refused too.
- Left without a choice, an action lists its options, 25 at a time (up to 100), narrowed by `search`. `sort_by` orders them
  by a stat as the dialogs' Sort by does: each option is added to the item and the build calculated with it in the
  comparison slot (the anoint list in the item's type's slot, as the window's), a little every frame. Measured headless on
  a real build: every anointable notable (875) in 2.3 to 2.6 seconds, an item's 137 to 304 Desecrated modifiers in 0.5 to
  1.4 seconds, longer in the window. One sort runs at a time; if the build changes meanwhile, it stops and says to run it
  again. The anoint list's values are kept off the tree's notables, which the window's own anoint list shares. Values and
  changes are rounded as Path of Building's stat comparisons show the stat (whole numbers for Life, one decimal for Full
  DPS).
- Measured on a real build: a page of 25 options 2.3 to 4.9 KB, of 100 at most 14 KB (Desecrated modifiers sorted), the
  anoint list's 100 notables 17.6 KB, 19.5 KB sorted, an item 0.65 to 2 KB, the base types 2.7 KB, 100 bases 13 KB. The
  limit is about 43 KB: an item result holds the item's text and its mod lines, at most about twice the 20,000 characters the
  `item` argument takes.
- Corrupting is not offered: Path of Building's own *Corrupt...* is still PoE1's.

`items_wishlist` answers what to look for in a slot, and which slot to upgrade first, with the same crafting. It changes
nothing and sends nothing: the item it gives is a wish, to try with `simulate` and to look for with `trade_query`.

- The goals are the Trader's stat weights: those given in `weights`, else the build's saved ones, else Full DPS 1 and
  Effective Hit Pool 0.5 (Combined DPS for a build that counts no skill in Full DPS). `gain` adds up each goal's change
  from the build as it is, in percent, times its weight, and, unlike the Trader's sum, does not stop at twice the value.
- What the build has and needs has a price, taken off `gain`, so that it goes only for clearly more: 3 a point of a
  resistance (each up to its maximum), 1 a percent of movement speed, and 2 a point of an attribute requirement or of
  Spirit, Mana or Life reserved beyond what there is, plus 50 for one the build meets today: the game then turns a gem,
  item or buff off, which Path of Building's numbers do not show. `lost` names what goes.
- The bases are, of each kind of the slot's type (sub type, implicits, runeforged), the two of the highest level up to
  `maxLevel` (default the character's); a weapon or off-hand keeps the worn type; `base` picks one instead. The three that
  do the most bare are filled with prefixes and suffixes one at a time, each the one that gains the most at `quality`
  (0 the lowest tier and roll, 1 the best; default Path of Building's affix quality). Then each place is tried once
  against the rest of its list, and what was chosen is tried on the 12 best other bases; from a better one it goes on in
  the same way. This finds a very good item, not always the best: filling every base, which is much slower, found more in
  5 of 38 slots of two builds, 10 at most in `gain`. Only the modifiers of a crafted item's prefix and suffix dropdowns:
  no essences, desecration or corruption.
- The worn item's anoint and runes are copied on. Left out: Time-Lost jewels, flasks, charms, the slots the window hides,
  and the weapon set the calculation does not use; an empty weapon slot needs a `base`. Without `slot`, the slots that
  cannot be searched are listed in `skipped`.
- It works a little every frame, one search or sort at a time; if the build changes meanwhile, it stops and says to run
  it again. A search of every slot starts no other one after 90 seconds and lists the rest in `skipped`. Measured headless
  on two real builds: one slot 0.7 to 2.2 s and 2.1 to 3.5 KB, every slot 19 and 24 s, 5.5 and 6.8 KB (the limit is
  32 KB); in the window it takes somewhat longer, as every frame is drawn too.

The Tree tools work on the active passive tree, through the Tree tab's own paths (a click on a passive, the weapon set
chosen with Alt+scroll, the attribute and choice dialogs and the attribute hotkeys, the tree selector and the Manage trees dialog, the convert
buttons), so every change shows in the window and marks the build unsaved. Passive changes can be undone with Ctrl+Z in the
Tree tab, one at a time, as clicks; as in the window, tree list changes have no undo.

- Passives are given by id (`tree_get` and `tree_search` list them) or exact name; a name several passives share (the
  attribute nodes, many small passives) is refused with the ids of the candidates and the notable near each. A passive
  with choices is also found by its own name, whatever was chosen.
- Allocating takes the shortest path, as a click; another route is taken by allocating its passives in order. A passive
  goes in the main tree unless `weaponSet` is 1 or 2, or 3 when the build has "Gain an additional Weapon Set". As in the window, keystones and jewel sockets go only in the main
  tree and not through weapon set passives, and ascendancy passives go in the main tree, but for the Master at Arms ones
  that go only in a weapon set, which need `weaponSet`; allocating a second of those linked to the same passive in the same
  weapon set takes the first off. Removing a passive removes
  the ones that depend on it, and the result lists them; to move a passive to the other weapon set, remove it and
  allocate it again in the same call.
- An attribute node allocated directly needs its attribute, as the window's dialog asks; the attribute nodes on a path
  get the last attribute chosen, Strength before any, and the result says which each got. The attributes offered are
  those the dialog lists: Strength, Dexterity and Intelligence, and others once a passive that unlocks them (such as
  Traveller's Wisdom) is allocated. Giving an attribute for an
  allocated attribute node changes it, as the hotkeys do.
- Quest rewards (Uhtred's Boon, the tattoos, Karui Lesson...) stand on their own in the tree: they are allocated without
  a path. The top bar's counter leaves them out of the passives, but one allocated in a weapon set counts in that set's
  points, as Path of Building counts it. `tree_search` finds them with `quest` in `types`; each keeps its own `type`.
- A passive with choices (the quest rewards that offer two or three, and ascendancy passives such as Lessons in War)
  allocated directly needs its choice, as the window's dialog asks, one of the choices `tree_search` lists as the
  dialog does; those on a path get their first choice, as a click gives them. Giving a choice for an allocated one
  changes it, whatever weapon set it is in, as the dialog a right click opens. Passives a choice hides (each Warband's passives behind Lessons in War)
  are left out of `tree_search`, as the window hides them. `tree_get` gives the choice made; `noChoice` marks one
  allocated without a choice, as a build without it saved or a build planner file leaves it. Saved builds keep the
  choices, and `import_character` brings the character's in, as the Import tab reads them.
- A passive of another ascendancy of the class switches to that ascendancy, as a click does; another class's ascendancy
  is refused (change the class with `build_edit`).
- The tree list action runs first, then the removals, then the allocations, on the tree it leaves active; all are checked
  on a copy of that tree before anything changes, so one that cannot be made leaves the build as it was. At most 100
  passives per call. New and copied trees do not become active, as in the window. Converting an older tree keeps the old
  one, as the button above it does, unless `replaceOld`; the result lists the passives the conversion did not keep.
- `tree_node_power` runs Path of Building's own node power calculation and Power Report on stand-ins for the tree's
  passives, so the Tree tab's own node power and heat map are left as they are. It calculates the build once per passive,
  a little every frame: 7 to 18 seconds of calculation for the whole tree on real builds, longer in the window, less with
  `maxDepth`. One runs at a time; if the build changes meanwhile, it stops and says to run it again.
- `tree_plan` plans on a copy of the active tree, so the build is left as it is. It measures every passive in reach once
  with Path of Building's calculator, searches the sets of passives with those numbers, measures the best ones for real,
  and searches again with what each passive is worth beside the best plan; then it puts the plan in the order to take it
  and works it out as `tree_set` would allocate it. Attribute passives take the attribute that helps the goals most, else
  the one with the least to spare over its requirement. It takes keystones only with `keystones`, no ascendancy or weapon
  set passives, none that are locked or have choices, and none that `avoid` names. It works a little every frame: 4 to 10
  seconds of calculation for 10 to 20 points on real builds, 15 for 40 (the most `points` takes), longer in the window.
  One runs at a time, `tree_node_power` included; if the build changes meanwhile, it stops. Up to 30 points nothing better
  was found by taking any branch of a plan away and spending its points again; with more, a plan can miss a somewhat
  better way to a far group of passives.
- `tree_get` lists the passives items grant (an amulet's anoint, other "Allocates" lines) as the calculation adds them to
  the tree, with the item and slot granting each, and whether the passive is also allocated; an item in the weapon set
  Path of Building does not calculate with grants nothing.
- There is no tree link: Path of Building has no official PoE2 tree link, and its own export leaves out weapon sets and
  attribute choices. Comparing trees, per-passive notes, importing tree links and the timeless jewel finder are not
  offered.

The Compare tools work through the Compare tab's own paths (its import, the build list and Remove, the set and skill lists
above its views, the Copy tree, Copy, Equip and Copy Config buttons, its Power Report), and read what its views show.
Comparisons are kept only while the build is open, as in the window: they are not saved with it and adding or changing
them does not mark the build unsaved, so `compare_set` works with a dialog open.

- A comparison is added from a build code, a build link (the same sites as `build_open`), a saved build in the builds
  folder, or a copy of the open build as it is now; it becomes the one shown. Comparisons are named by number or label.
- `compare_get` gives the Summary's stats as the tab writes them, and on request the other views: passives only one side
  has (small passives counted, all of them in pages), passives in another weapon set or with another attribute, each
  slot's items with the tab's (match) / (different) / (missing) / (extra) mark (as the tab, two items with the same name
  match), skill groups paired as the tab pairs them, the Calcs rows and the Configuration options that differ. Only
  differences unless `onlyDifferences` is false. Measured on real builds: about 22 KB with every view, 9 to 21 KB per view
  with everything listed, up to 42 KB for every option with `configShowAll`; asking for all of it at once is refused as
  over the 48 KB limit.
- `compare_copy` copies as the buttons: a tree copy is titled "<title> (Compared)", leaves its jewels out and becomes
  active only with `use`. An item is equipped only in a slot the open build shows and that takes it (not Ring 3 without the
  extra ring slot, nor a jewel socket its tree does not allocate; a weapon swap slot whichever weapon set the Items tab
  shows); copying it to the item list is always allowed. The configuration copy keeps the
  options only the open build has, and the result lists those that still differ. Item copies can be undone with Ctrl+Z;
  tree and configuration copies add no undo step, as in the window.
- `compare_power` runs the tab's own calculation on its own, so the tab's report, metric and check boxes stay as they
  are; it took under a second on real builds. One runs at a time; it stops if either build changes meanwhile.

`import_character` works through the Import/Export tab's character import: the character is picked in its League and
character lists, the tab's check boxes apply, and the tree, items and skills are imported as its buttons do (both from
one download). Only the user can sign in, with **Authorize with Path of Exile** on that tab; the tool never shows the
login and refuses when Path of Building is not signed in. This fork is not registered with Grinding Gear Games and signs
in with Path of Building's registration, so the page that asks for permission may show that name; it may also warn that
the request cannot be verified, as it does for every program that runs on a desktop. As in the window, importing the
tree also sets the level, the resistance penalty and the broken boss faces in the Configuration (quest rewards are
passives on the tree); the result lists them, with the items Path of Building could not import and the mod lines it does
not understand. Characters of other accounts are imported as build links.

The Party tools work through the Party tab's own controls (the Import button with the destination list and Append box,
Clear, Disable Party Effects, Rebuild All, the text boxes) and the Import/Export tab's *Export Support* check box, so
every change shows in the window and marks the build unsaved; the result lists the side bar stats that moved.

- A party member is imported from a build code (or build XML), a build link (the same sites as `build_open`) or a saved
  build in the builds folder. It must have been saved with *Export Support* on: a build without it, or without anything
  for the destination chosen, is refused before anything changes (the window would empty the destination and import
  nothing). Without `append` the destination's boxes are replaced; with it, they are added to, except curses and link
  skills, which still replace, as in the window.
- The tab's own destination list, Append box and code box are left as the user had them; only the boxes change.
- As in the window, Clear empties the boxes of the destination chosen and stops the auras, curses, warcries and links in
  them, and it stops every enemy condition and modifier whatever the destination (until Rebuild All, which reads the
  boxes again), but it keeps the party member stats in effect with their box empty until Rebuild All (`effects: true`)
  or Disable Party Effects (`effects: false`). A replaced box takes effect only with Rebuild All, and Disable Party
  Effects keeps the boxes' text. `party_get` names the boxes with text that is not in effect (`inactiveNote`) and those
  still in effect with their box empty (`emptyBoxNote`), and `effectsOn` says whether anything from the tab is in
  effect (false after Disable Party Effects until Rebuild All). A replaced box's text goes in as a paste does (characters outside ASCII become '?'), so
  Ctrl+Z in the tab undoes it; text with other control characters than line breaks and tabs is refused.
- `party_set` changes, in order: clear, import, text, effects, Export Support; everything is checked first, and clear and
  import go in separate calls. A call that changes nothing leaves the build saved and says `unchanged`. It refuses while
  the tab is downloading a build for its own Import button.
- *Export Support* is the open build's own setting: with it on, its code, link or file carries its auras, curses, enemy
  conditions and modifiers and party member stats for other builds' Party tabs, and `party_get` lists those sections.
- Measured with a real build's export (a level 93 Blood Mage: party member stats, 20 enemy conditions, 7 enemy modifiers)
  imported into a new build: `party_get` 1.3 KB, 2.3 KB with every box's text (limit 64 KB); `party_set` 1.5 KB (limit
  32 KB). The lists are not paged: a destination holds one support's few effects.

`simulate` works a change out with the calculator Path of Building's tooltips use, so its numbers are the ones the window's
tooltips show, and nothing in the build or the window changes.

- An item, a rune, flasks and charms are taken and checked as `items_set` takes them (`equip`, `unequip`, `characterRune`,
  `toggle`), passives as `tree_set` takes them (`allocate`, `remove`), options as `config_set` takes them (`config`); one
  that cannot be made refuses the call. The calculator compares one slot at a time, so one item or one rune per call; the
  rest combine with it.
- Flasks and charms are switched as their check boxes are, for the calculation only. Passives are made on a copy of the tree,
  worked out as the tree selector's tooltip works out another tree; an item's jewel socket is checked against the tree they
  leave. Options are set as the Configuration tab's tooltips set them, then put back.
- Gems and skill groups are taken and checked as `skills_set` takes them (`groups`) and reported as it reports them. They
  are changed on a copy of the Skills tab, and the whole build is calculated with that copy, as after a change.
- `blocked` is what the changes add or make worse of what the game would not allow, and `alreadyBlocked` what the build
  did not meet before them and still does not. Ask about a set of changes in one call: three supports can each fit and
  not fit together.
- `mainSkill` measures by another group, active skill, stat set or part, before and after, without switching to it; alone
  with `fields`, it reads another skill's numbers. With `groups`, "before" is that group without the changes, or, when the
  changes add it, the build as it is.
- As the tooltips do, it keeps the character level as it is, even when the level is automatic (the result says so). It
  calculates with the measured skill's weapon set, so an item in the other set changes nothing (the result says so too).
- Measured on real builds: at most 0.09 s and about 1 KB, with gems or `mainSkill` 0.1 s, at most 0.5 s, so it answers at
  once. For the best supports of a skill, use `skills_best_supports`; `skills_rank_supports` ranks single gems.

`items_compare` does for up to 20 items what `simulate` does for one, and puts them in order: what you pasted from the game
or the trade site, what the client found or wrote, the build's own items, uniques and rare templates, in one list.

- Each item goes in the slot it names, else in the one given for all, else in the slot where it does most: of those the
  window shows and that take it, in the weapon set Path of Building calculates with, and the passive tree's allocated
  sockets. An item the build wears is measured where it is.
- The goals, `gain`, `stats` and `lost` are those of `items_wishlist`; the side bar stats, `blocked` and the raw `fields`
  are those `simulate` gives for the item alone. What the game would not allow comes last, whatever it gains. An item
  that cannot be read or goes in no slot is named in `skipped`, with why, and the others are compared.
- Path of Building knows no prices, so the result has none: weighing them is up to you and the client.
- It works a little every frame; if the build changes meanwhile, it stops and says to run it again. Measured headless on the
  Grim Pillars build: 20 rings, each in both ring slots, 0.2 s and 17 KB (21 KB with 10 `fields`; the limit is 48 KB), 20
  jewels, each in 6 sockets, 0.4 s; in the window it takes somewhat longer, as every frame is drawn too.

`calcs_breakdown` reads the Calcs tab as it draws it: the cells' values, and a cell's breakdown through the tab's own
breakdown pane, run on a stand-in so the user's pinned breakdown stays as it is.

- It details the skill, stat set, part, mode and actor the tab has chosen, or another given for the call (`group`,
  `activeSkill`, `statSet`, `skillPart`, `mode`, `minion`), chosen as the tab's dropdowns choose them. The tab's selection
  and the choices a calculation fills in on the skill groups (which the build saves) are put back afterwards. The minion's
  own choices (which minion, its skill) stay the tab's.
- A cell is named by its id (as listed), the output it shows, its breakdown or its labels; several cells the tab shows for
  one name are refused with their ids. A breakdown's tables show at most 100 rows each (real builds measured at most 35).

`trade_query` works like *Find best* in the Items tab's Trader (*Trade for these items*), without opening it: its rows, its
Query Options dialog and its stat weights. What is not given is what the Trader last had, and the Trader's own choices and
results and the build's saved trade weights are left as they are.

- It runs Path of Building's own weight generator, which calculates the build once per modifier that can appear on the item,
  a little every frame (a few seconds; 2 to 3 seconds for Megalomaniac on real builds). If the build changes meanwhile, it
  stops and says to run it again. A slot the Trader cannot weight (flasks, charms) is refused with its reason, and so is a
  choice the dialog does not offer for the slot (`minWard`, the minimum Runic Ward, is for armour, shields and foci).
- The league is the one given, else the one chosen in the Trader, else the one of the character last imported into the
  build, which the build file keeps. When none is known, the client is told to ask you.
- Nothing is sent: `link` holds the whole search. You open it on the trade site and paste the items you like to the client,
  which compares them on the build with `items_compare`. Path of Building knows no prices; weighing them is up to you and
  the client.

Links from the other sites Path of Building knows (poe2db, Pastebin, Rentry) are refused for now: no real PoE2 link from
them could be checked yet.

Large results come in pages (`offset`, `next_offset`): a build's XML is often 40 to 150 KB, so it is returned 20000
characters at a time, `config_get` lists every option 50 at a time (up to 200), `skills_rank_supports` its candidates 25 at a time,
`loadouts_get` its loadouts 25 at a time (up to 50), `skills_minions` its monsters 20 at a time (up to 50),
`items_get` the build's items not equipped 10 at a time (up to 25), `items_db_search` its results 25 at a time (up to 100), `items_craft` its options and bases 25 at a time (up to 100; 875 anointable notables),
`tree_get` the allocated passives 100 at a time (up to 200), `tree_search` and `tree_node_power` their passives 25 at a
time (up to 100), `compare_get` the Calcs rows 50 at a time (up to 200) and the differing passives 100 at a time (up to
200), `compare_power` its rows 25 at a time (up to 100), `import_character` the characters 50 at a time (up to 200), `build_import_planner` the .build files 50 at a time (up to 100), and
`calcs_breakdown` the Calcs tab's cells 50 at a time (up to 200; real builds have 240 to 330).

## What the game does not allow

The tools say under `blocked`, in short sentences, what the game would not allow, so that a client does not advise it.
Only what is certain is said: what cannot be known for sure is left unsaid.

- Items (magic and rare): no more prefixes, suffixes or modifiers in all than the item can have; one crafted modifier,
  and what the item's own lines allow on top (the rune Astrid's Creativity); one modifier of a group; no modifier above
  the item level (fractured, crafted and desecrated ones apart); a corrupted, mirrored or sanctified item cannot be
  crafted on; a desecrated item cannot be desecrated again.
- Essences: Lesser, plain and Greater ones work on magic items and make them rare; Perfect ones and the corrupted ones
  work on rare items and take a random modifier off first.
- Skills: at most 5 support gems in a skill; one support of a category in a skill; each support needs 5 of its
  attribute, added up over the whole character; only as many lineage supports and skill groups as the character can
  have.
- The character: the level and attributes gems and items need; no more Spirit, Mana or Life reserved than there is; only
  as many charms as the belt has room for; jewels and runes with a limit.

The rules are the game's own help texts, which Path of Building carries (`src/Data/KeywordPopups.lua`), and the warnings
of its calculation; which items an essence works on, and that it can make a magic item rare, come from the item texts on
poe2db and the wiki. Not checked: how many support sockets a gem has, what currency the player owns, Kalguuran supports
(Path of Building does not mark them), supports with global benefits in several persistent skills, rolls the game could
not give, and lines pasted without their marks beyond what is certain about them.

## Prompts

The server also offers MCP prompts: ready requests a client shows its user, often as slash commands, that walk the
client through the tools for one job. Their text is in English; each tells the client to answer in the user's language
and to keep game terms (item, base, mod, gem, skill, passive and stat names) exactly as Path of Building shows them,
untranslated.

| Prompt | Arguments | What it does |
|---|---|---|
| `analyze_build` | `focus` (optional), for example `bossing` | Reads the open build (stats and warnings, Configuration, tree, items, skills, notes), reports strengths and weaknesses, and recommends only changes measured with `simulate` |
| `best_upgrade` | `slot`, `budget` (both optional) | Finds item upgrades (what to look for with `items_wishlist`, uniques and rare templates, crafted items, and items you pick from a trade search it makes for you to open), compares them with `items_compare` and ranks them; equips only when asked |
| `party_setup` | `support` (required): a build code or link exported with Export Support | Imports the support player's build into the Party tab with `party_set` and shows what it changes |

Prompts change nothing by themselves: each is one user message; the client then calls the tools, under the same rules as
any other call.

## Troubleshooting

- **The status shows an error about the port:** another program uses it. Choose another port and update the client.
- **The client gets 401:** the token in the client does not match; copy the configuration or the address again.
- **The client cannot connect:** Path of Building is not running, or the server is off. Start it, then reconnect the client.
  The connector (the desktop app's extension, and Claude Code with **Copy for Claude Code**) does that by itself.
- **Requests are slow while the window is idle:** nothing to do. While nobody uses the window the server waits up to 90 ms
  for a request between frames, so Path of Building uses little CPU in the background (measured: about 0.8% of one core
  minimised, about 3% visible on another screen); a request is still answered at once.
- **Responses arrive broken:** security software that inspects local web traffic can rewrite responses. The server answers
  HTTP/1.1 requests in the framing such software was seen to pass through intact; HTTP/1.0 replies were seen being
  corrupted by it, so use a client that speaks HTTP/1.1, or allow local connections to Path of Building in that software.

## For developers

| File | Purpose |
|---|---|
| `src/Modules/McpHttp.lua` | Parses HTTP/1.1 requests and composes responses. No sockets. |
| `src/Modules/McpProtocol.lua` | MCP over Streamable HTTP: protocol versions, Host/Origin/token checks, argument validation, prompts. No sockets. |
| `src/Modules/McpServer.lua` | The LuaSocket listener polled from `main:OnFrame`, its settings, the idle wait. |
| `src/Modules/McpSettingsDialog.lua` | The *Local MCP server* dialog. |
| `src/Modules/McpTools.lua` | The tool framework: registration, calls, dialogs, deferred results, size limits, paging; the prompts. |
| `src/Modules/McpTools/*.lua` | The tools, one file per area of the window. |
| `src/Modules/McpSafetyCopies.lua` | The safety copies: when one is made, where, which are deleted, and which build one belongs to. |
| `src/Modules/McpConnector.js` | The connector: a stdio server without dependencies that Claude Code runs, and the desktop app's extension. It posts to Path of Building, with the port and token from the settings file, and answers for it while it is closed. Its own tool, `app_start`, starts it: added to the tool list the client gets, not remembered or compared, and only for 2025-11-25 messages. |
| `mcpb/` | The Claude desktop app extension's `manifest.json`, and the connector's tests: `node --test mcpb/test/*.test.js`. |

**Settings.** The server's settings are the `McpServer` element of the settings file: `enabled`, `port`, `token` and
`folder`, the folder the program's `.exe` is in (`GetRuntimePath`, left out when empty), which `app_start` starts it from.

**Protocol.** One endpoint, `POST /mcp` (or `/mcp/<token>` from a client that sends no `Authorization` header), answered with `application/json` (no event stream; `GET` and `DELETE` get 405). It
serves protocol version 2026-07-28 (no `initialize`; version and client capabilities in every request's `_meta`, mirrored
in the `MCP-Protocol-Version`, `Mcp-Method` and `Mcp-Name` headers; `server/discover`) and, for clients that start with
`initialize`, version 2025-11-25. No session ids are issued. Prompts: `prompts/list` and `prompts/get`, with the `prompts`
capability (in `initialize` and `server/discover`), in both versions; 2026-07-28 caches the list as it does the tool list
and mirrors the prompt's name in `Mcp-Name`. Prompt arguments are checked before the prompt is made: strings only, only
the prompt's own, required ones present and not blank (-32602 otherwise, as for an unknown prompt, whose message lists the
prompts).

**Frames.** Everything runs on the main thread between frames, on the objects the UI uses. SimpleGraphic skips `OnFrame`
for an unfocused window unless a coroutine is yielded, so while the server runs it keeps one yielded and `McpServer:Poll`
waits in `socket.select` (at most 90 ms) while nobody uses the window. A deferred tool call (a download, a support ranking) can do some work every frame until it answers; the
window does not wait idle while one is pending. Changes to Path of Building's own files are
kept to hooks: `main:ProcessModeChange`, `main:SettingsPath` (an installed copy's `Settings-MCP.xml`) and the server calls in `Main.lua`, `buildMode:ProcessBuildFlag` and
`buildMode:HasUnsavedChanges` in `Build.lua`, each Configuration option control's `eligible` in `ConfigTab.lua`
(whether the build shows the option, whatever the search box and *Show All* say), and `ScanFolder` in
`BuildListHelpers.lua` (the build list reads the safety copies only once their folder is opened).

**Safety copies.** A copy is a build file with a comment at its end that names its build; Path of Building leaves comments
out when it saves, so one the user saved over is no copy any more. Composing one is made to leave no trace in the window
(the Notes tab's colour codes, the tree search). `Server:Tools()` gives them to the tools it loads itself, so the specs'
registries make none. Measured on a 42 KB build: 30 ms per copy with 20 there, and nothing when one has the same contents.

**Adding a tool.** Register it in the matching `McpTools/*.lua` with `T.Tool { name, title, description, input, required,
readOnly/destructive/idempotent/openWorld, modifies/usesDialog/replacesBuild, needsBuild, maxBytes, run }`. Call the same
functions the window's controls call, so behaviour stays identical. Fail with `T.Fail(message)` and say what to do instead.
Call `ctx:Changed()` after changing the build: the framework marks it unsaved, recalculates it and reports the side bar
stats that changed. Measure the tool's results on real builds before setting `maxBytes`, and page long lists with `T.Page`.
Keep its description within 900 characters, and the server's instructions within 1,200; a spec holds both limits. A client
sends a tool's texts to the AI with every look at it, and Codex adds the whole instructions each time (before that it shows
their first 247 characters). Say what the tool does, when to choose it before another and what its result means, and
every fact that would go wrong without a word, such as a copied tree not being the active one. Leave out what an
argument's own text or a refusal says, and write the rest in this guide.
A tool that needs another tab's checks gets them through `T` from that tab's file (`simulate` uses `T.SimulateItems`,
`T.SimulatePassives`, `T.SimulateSkills` and `T.SimulateConfig`), and its file loads after those files.
What the game would not allow is in `Rules.lua`, which loads after `Goals.lua`: `T.ItemBlocked(item)` for an item as it
stands, and `T.Problems` for a build as calculated, whose lists before and after a change `T.NewProblems` compares.
What the tools that advise on upgrades aim for is in `Goals.lua`, which loads first: `T.StatWeights(tradeQuery, given)`
gives the stat weights to go by, as `trade_query` takes them, and `T.Goals(weights, base)` scores calculator outputs
beside `base`, at the prices `items_wishlist` uses.

**Tests.** `spec/System/TestMcp*_spec.lua` drive the protocol, the server (with a stand-in socket library) and the tools
headless: `docker-compose up`, or `busted --lua=luajit -p TestMcp`. Headless, `Deflate`/`Inflate` and file searches are
stubs and nothing downloads, so the specs stand in for them (on `_G`: busted gives each spec file its own environment).
The Trade spec fails when a tool downloads anything, and when an MCP file has code that asks the trade site for something.

**Releasing.** Write the release's page in `.github/mcp_release_notes.md`, its news as `* ` lines under
`## What's new in <version>`, and push it. Then run the *MCP release* workflow in the fork's Actions tab from
`path-of-mcp`, with the version of the
official release it contains followed by `-mcp.N` (`0.28.1-mcp.1`, `0.28.1-mcp.2`, then `0.29.0-mcp.1` once 0.29.0 is
merged in), and, when the official version has no tag (0.28.1 has none), its full commit. It runs the specs
(`.github/mcp_specs.sh`: a spec file that also fails in the official release it is based on,
with no more failures there, only warns, since official releases sometimes ship with failing specs), and with
`.github/mcp_release.py` adds the release to `changelog.txt` (the news from its page, so the update popup shows them),
rewrites `manifest.xml` (new hashes, the version, download
URLs pointing at this fork), builds and checks the portable zip, builds the installer from it (`mcp_release.py installer`,
with NSIS and `.github/mcp_installer.nsi`), packs the Claude desktop extension from `mcpb/manifest.json` and the
connector (`mcp_release.py extension`, after the connector's tests pass), tags `v<version>`, publishes the release, and
moves the fork's `master` and `beta` branches to that commit. Installs
read `manifest.xml` and download changed files from `master`: every Save in **Options** sets the install's branch to
`master`, or `beta` with *Opt-in to weekly beta test builds* ticked, so both must hold our release. Only the workflow
moves them: never use *Sync fork* on them, or installs update to the official version and lose the server.
`manifest.xml` on `path-of-mcp` stays as upstream has it.
To bring in a new official version, merge it (its tag, or `upstream/master`) into `path-of-mcp`; Filipe Cavalcante's
changes come in the same way, from `feature/mcp-server` in their repository. Merge, never rebase. The *MCP official
version* workflow looks once a day whether there is one, and opens an issue for it, assigned to the maintainer.
Lua changes need Path of Building restarted, and the client reconnected, to take effect.
