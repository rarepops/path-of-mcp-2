# Path of MCP 2

**The Path of Exile 2 build planner that your AI assistant can use too.**

Path of MCP 2 is a fork of [Path of Building 2](https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2). It is the same program with one addition: an AI app on your computer, such as Claude or ChatGPT, can work with the build you have open. You ask in plain words, it tries things in Path of Building, and it answers with Path of Building's own numbers.

<p float="middle">
  <img alt="The passive tree in Path of Building" src="https://github.com/user-attachments/assets/225bf25f-1ac4-4639-b280-565a24d2a2fc" width="48%" />
  <img alt="The items of a build in Path of Building" src="https://github.com/user-attachments/assets/de8e6dc0-1e1a-46c5-b8a4-18877e67d48d" width="48%" />
</p>

## What you can ask

- *How should I spend my next 15 passive points for poison damage?*
- *What are the best supports for Gas Arrow?*
- *Which slot should I upgrade first, and what should I look for?*
- *Which of these three rings is best for me?* (paste them from the game or the trade site)
- *Where does my crit chance come from?*
- *What does this guide do differently from my build?* (paste its link)
- *What is my weakest defence against a pinnacle boss?*

It can also craft items, change skills, import your characters, manage loadouts and saved builds, and export a build to the game's own build planner. [The guide](docs/mcp.md#tools) lists everything.

## Why not just ask the AI?

- **Real numbers.** An AI on its own guesses. Here Path of Building calculates every number, for your build.
- **It tries first.** It can test an item, a gem, a passive or a setting without changing your build.
- **It knows what the game refuses,** such as a second crafted modifier on an item, or more supports than your attributes can carry.
- **You stay in control.** Every change shows in the window, your build is never saved unless you ask, and there are safety copies to go back to.

It is still an AI and can be wrong. Check a suggestion in the window before you spend currency on it.

## Get started

You need Windows and an AI app that can use local MCP servers. The Claude desktop app is the easiest. On Linux it runs through Wine: [here is how](docs/mcp.md#on-linux).

1. **Install it.** Download `Path-of-MCP-2-Setup.exe` from the [latest release](https://github.com/rarepops/path-of-mcp-2/releases/latest) and run it. It is not signed, so Windows may warn you: click **More info**, then **Run anyway**. It installs next to the official Path of Building, leaves that one alone and shows the same builds.
2. **Turn it on.** Open **Options** (bottom left), click **Configure...** next to *Local MCP server*, tick **Enable MCP server** and click **Save**.
3. **Connect your AI app.**
   - *Claude desktop app:* download `Path-of-MCP-2.mcpb` from the same page. In the app, open **Settings** → **Desktop app**, click **Manage** next to **Extensions**, drag the file there and click **Install**.
   - *Claude Code:* in the dialog of step 2, click **Copy for Claude Code** and run the line in a terminal. It needs [Node.js](https://nodejs.org) 18 or later.
   - *ChatGPT desktop app:* in the same dialog, click **Copy for ChatGPT**. In the app, open **Settings** → **MCP servers**, click **Add server**, choose **Streamable HTTP**, paste the address, save and restart. Open Path of Building before you begin a chat. [The guide](docs/mcp.md#chatgpt-and-codex) has more, and Codex.
   - *Another app:* **Copy client configuration** in the same dialog gives you what it needs.
4. **Ask.** Open a build and try: *Look at the build I have open in Path of Building. What are its weak points?*

There is a portable version as well. [The guide](docs/mcp.md#running-path-of-mcp-2) has it and all the details.

## Good to know

**It is a planner, not a bot.** It does not read, change or play the running game. The only files they share are those of the game's own build planner, when you ask for them.

**Signing in is optional,** and only needed to import your own characters or to use Path of Building's Trader. Path of MCP 2 is not an app registered with Grinding Gear Games: it signs in with Path of Building's registration. So the page that asks for your permission may show that name, and it may warn you that the request cannot be verified. You sign in on pathofexile.com itself. The program never gets your password, and your AI app never sees the login.

**You do the trading.** It works out what to search for and gives you a link to the official trade site. Paste back the items you like, and it compares them on your build. It buys nothing, lists nothing and messages no one.

**What your AI app sees.** The server is off until you turn it on, and only programs on your own computer that have its token can use it. What your AI app reads through it, such as your build, your items and the names of characters you import, goes to the company behind that app, like anything you type into it.

**The rules.** Grinding Gear Games [permits programs that run apart from the game, but does not encourage them](https://www.pathofexile.com/developer/docs). In December 2026 its rules said nothing about AI apps like this one. It can change them at any time.

## Known limitations

- **Vague questions get vague answers.** *"Make my build better"* leaves the AI to guess what you want. Tell it which skill, what for (bosses, maps, staying alive), what you can spend and what has to stay. *"Plan 12 points for Gas Arrow's poison damage and keep my life"* works far better than *"fix my tree"*.
- **"Best" means best for the stat you asked for.** Ask only for damage and it will give up comfort, mana or area to get it.
- **It knows what Path of Building knows.** A modifier Path of Building does not understand (red in the window) counts for nothing, and the enemy, buffs and charges set in the Configuration tab change every number.
- **Some things count as always true.** Concoct II's damage, for example, is counted as if your life flask never ran out.
- **Some things it cannot see:** how many support sockets your gems have, what you own, and what feels good to play.
- **It does not know prices.** It tells you what each item does for your build. Whether that is worth the money is for you and your AI to weigh.
- **New patches take a while.** A change in the game has to reach Path of Building first, and then this fork.
- **It is made for Windows.** On Linux it runs through Wine, but without the extension for the Claude desktop app. On both, Path of Building has to be open while the AI works in it.

## The rest of Path of Building

Everything [the official version](https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2#features) does is here, and new official versions are merged in. The version number tells which one you have: 0.28.1-mcp.3 is the third release on the official 0.28.1. It updates itself from this repository. What is new is on the [releases page](https://github.com/rarepops/path-of-mcp-2/releases), and in the [changelog](CHANGELOG.md) for the official versions.

## Questions, bugs and ideas

Please bring them [here](https://github.com/rarepops/path-of-mcp-2/issues). This is a separate project: the Path of Building Community and Grinding Gear Games neither make nor support it.

How it works inside is in [the guide](docs/mcp.md#for-developers). To contribute to Path of Building itself, see [its instructions](CONTRIBUTING.md).

## Credits

Path of Building is the work of the [Path of Building Community](https://github.com/PathOfBuildingCommunity) and its [contributors](https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2/graphs/contributors). The MCP server this project is based on can be found at [filipecavalc/PathOfBuilding-PoE2-mcp](https://github.com/filipecavalc/PathOfBuilding-PoE2-mcp).

## Licence

[MIT](https://opensource.org/licenses/MIT), like both projects it is based on. For 3rd-party licences, see [LICENSE](LICENSE.md). The licencing information is considered to be part of the documentation.

This product isn't affiliated with or endorsed by Grinding Gear Games in any way.
