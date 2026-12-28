local McpTools = LoadModule("Modules/McpTools")
local McpProtocol = LoadModule("Modules/McpProtocol")
local McpServer = LoadModule("Modules/McpServer")

local PORT = 49291
local TOKEN = "0123456789abcdef0123456789abcdef"
local MODERN = "2026-07-28"
local LEGACY = "2025-11-25"

-- Tools other changes are adding at the same time; a prompt may name them before their files register them.
local COMING = { "loadouts_get", "loadouts_set", "party_get", "party_set", "skills_minions", "items_craft",
	"build_export_planner", "builds_manage", "build_upload", "items_compare" }

local SUPPORT = "https://pobb.in/abc"

local registry, protocol

local function newProtocol(prompts)
	return McpProtocol.New({
		port = PORT,
		getToken = function() return TOKEN end,
		serverInfo = { name = "path-of-building-poe2", title = "Path of Building (PoE2)", version = "0.1" },
		instructions = "Use the tools to read the open build.",
		tokenHint = "copy it from Options, MCP server",
		tools = registry.tools,
		prompts = prompts,
		log = function() end,
	})
end

-- Send one JSON-RPC request; returns the HTTP status and the decoded body.
local function send(method, params, headers)
	local h = { host = "127.0.0.1:" .. PORT, authorization = "Bearer " .. TOKEN, ["content-type"] = "application/json" }
	for name, value in pairs(headers) do
		h[name] = value ~= false and value or nil
	end
	local responses = { }
	protocol:HandleHttp({
		method = "POST", path = "/mcp", version = "1.1", headers = h,
		body = McpProtocol.Encode({ jsonrpc = "2.0", id = 1, method = method, params = params }),
	}, function(response)
		table.insert(responses, response)
	end)
	assert.are.equals(1, #responses)
	return responses[1].status, McpProtocol.Decode(responses[1].body)
end

-- A 2025-11-25 request after initialize.
local function legacy(method, params)
	return send(method, params, { ["mcp-protocol-version"] = LEGACY })
end

-- A 2026-07-28 request, with its _meta and the headers that mirror it.
local function modern(method, params, headers)
	params = params or { }
	params._meta = {
		["io.modelcontextprotocol/protocolVersion"] = MODERN,
		["io.modelcontextprotocol/clientCapabilities"] = McpProtocol.Object(),
	}
	local h = { ["mcp-protocol-version"] = MODERN, ["mcp-method"] = method }
	if method == "prompts/get" then
		h["mcp-name"] = params.name
	end
	for name, value in pairs(headers or { }) do
		h[name] = value
	end
	return send(method, params, h)
end

local function promptText(name, args)
	local _, body = legacy("prompts/get", { name = name, arguments = args })
	assert.is_truthy(body.result, body.error and body.error.message)
	assert.are.equals(1, #body.result.messages)
	local message = body.result.messages[1]
	assert.are.equals("user", message.role)
	assert.are.equals("text", message.content.type)
	return message.content.text
end

describe("MCP prompts", function()
	before_each(function()
		registry = McpTools.Default()
		protocol = newProtocol(registry.prompts)
	end)

	describe("protocol", function()
		it("offers the prompts capability after initialize and in server/discover", function()
			local _, body = send("initialize", { protocolVersion = LEGACY, capabilities = McpProtocol.Object() }, { })
			assert.are.same({ listChanged = false }, body.result.capabilities.prompts)
			_, body = modern("server/discover")
			assert.are.same({ listChanged = false }, body.result.capabilities.prompts)
		end)

		it("lists the prompts with their arguments in both protocol versions", function()
			local status, body = legacy("prompts/list")
			assert.are.equals(200, status)
			local names = { }
			for _, prompt in ipairs(body.result.prompts) do
				table.insert(names, prompt.name)
				assert.is_string(prompt.title)
				assert.is_string(prompt.description)
				assert.is_table(prompt.arguments)
			end
			assert.are.same({ "analyze_build", "best_upgrade", "party_setup" }, names)
			assert.are.same({ { name = "focus", description = "What to focus on, for example 'bossing', 'mapping' or 'defence' (optional).", required = false } },
				body.result.prompts[1].arguments)
			assert.is_true(body.result.prompts[3].arguments[1].required)
			assert.is_nil(body.result.ttlMs)
			status, body = modern("prompts/list")
			assert.are.equals(200, status)
			assert.are.equals(3, #body.result.prompts)
			assert.are.equals("complete", body.result.resultType)
			assert.are.equals("private", body.result.cacheScope)
			assert.is_number(body.result.ttlMs)
		end)

		it("gets a prompt with its arguments in both protocol versions", function()
			local status, body = legacy("prompts/get", { name = "party_setup", arguments = { support = SUPPORT } })
			assert.are.equals(200, status)
			assert.is_string(body.result.description)
			assert.is_truthy(body.result.messages[1].content.text:find(SUPPORT, 1, true))
			status, body = modern("prompts/get", { name = "analyze_build", arguments = { focus = "bossing" } })
			assert.are.equals(200, status)
			assert.are.equals("complete", body.result.resultType)
			assert.is_truthy(body.result.messages[1].content.text:find("focusing on bossing", 1, true))
		end)

		it("refuses a missing or blank required argument", function()
			for _, args in ipairs({ McpProtocol.Object(), { support = "  \n" } }) do
				local status, body = legacy("prompts/get", { name = "party_setup", arguments = args })
				assert.are.equals(200, status)
				assert.are.equals(-32602, body.error.code)
				assert.are.equals("Invalid arguments: support is required", body.error.message)
			end
			local _, body = legacy("prompts/get", { name = "party_setup" })
			assert.are.equals("Invalid arguments: support is required", body.error.message)
		end)

		it("refuses unknown arguments, values that are not strings, and arguments that are not an object", function()
			local _, body = legacy("prompts/get", { name = "analyze_build", arguments = { focus = 3, depth = "deep" } })
			assert.are.equals(-32602, body.error.code)
			assert.are.equals("Invalid arguments: depth is not an argument of analyze_build (its arguments: focus); focus must be a string", body.error.message)
			_, body = legacy("prompts/get", { name = "analyze_build", arguments = { "bossing" } })
			assert.are.equals("arguments must be an object", body.error.message)
		end)

		it("refuses an unknown prompt, naming the prompts", function()
			local _, body = legacy("prompts/get", { name = "timeless_jewel" })
			assert.are.equals(-32602, body.error.code)
			assert.are.equals("Unknown prompt: timeless_jewel (the prompts: analyze_build, best_upgrade, party_setup)", body.error.message)
			local status
			status, body = modern("prompts/get", { name = "timeless_jewel" })
			assert.are.equals(200, status)
			assert.are.equals(-32602, body.error.code)
		end)

		it("needs the prompt's name in params and in the Mcp-Name header for 2026-07-28", function()
			local status, body = modern("prompts/get", { name = "analyze_build" }, { ["mcp-name"] = "best_upgrade" })
			assert.are.equals(400, status)
			assert.are.equals(-32020, body.error.code)
			status, body = modern("prompts/get", { }, { ["mcp-name"] = "analyze_build" })
			assert.are.equals(400, status)
			assert.are.equals("params.name must be the name of a prompt", body.error.message)
		end)

		it("offers no prompts when it has none", function()
			protocol = newProtocol(nil)
			local _, body = send("initialize", { protocolVersion = LEGACY, capabilities = McpProtocol.Object() }, { })
			assert.is_nil(body.result.capabilities.prompts)
			_, body = legacy("prompts/list")
			assert.are.equals(-32601, body.error.code)
			local status
			status, body = modern("prompts/get", { name = "analyze_build" }, { ["mcp-name"] = false })
			assert.are.equals(404, status)
			assert.are.equals(-32601, body.error.code)
		end)

		it("is served by the MCP server with the tool framework's prompts", function()
			local server = McpServer.New({ tools = registry })
			assert.are.equals(registry.prompts, server:NewProtocol().options.prompts)
		end)
	end)

	describe("text", function()
		local function everyText()
			return {
				analyze_build = promptText("analyze_build", McpProtocol.Object()),
				analyze_build_focus = promptText("analyze_build", { focus = "mapping" }),
				best_upgrade = promptText("best_upgrade", McpProtocol.Object()),
				best_upgrade_slot = promptText("best_upgrade", { slot = "Helmet", budget = "20 exalted" }),
				party_setup = promptText("party_setup", { support = SUPPORT }),
			}
		end

		it("names only tools that exist", function()
			local known = { }
			for _, def in ipairs(registry.tools.list()) do
				known[def.name] = true
			end
			for _, name in ipairs(COMING) do
				known[name] = known[name] or "coming"
			end
			for key, text in pairs(everyText()) do
				local named = 0
				-- Tool names are lower case words joined by underscores; the prompts write fields in camelCase.
				for word in text:gmatch("[%w_]+") do
					if word:match("^%l[%l%d]*_[%l%d_]+$") then
						assert.is_truthy(known[word], key .. " names " .. word .. ", which is not a tool")
						named = named + 1
					end
				end
				assert.is_true(named > 0, key .. " names no tool")
			end
		end)

		it("tells the client to answer in the user's language and keep game terms untranslated", function()
			for key, text in pairs(everyText()) do
				assert.is_truthy(text:find("Answer in the language the user writes in.", 1, true), key)
				assert.is_truthy(text:find("exactly as Path of Building shows them, untranslated", 1, true), key)
			end
		end)

		it("best_upgrade asks items_wishlist which slot to upgrade first and what to look for in it", function()
			local plain = promptText("best_upgrade", McpProtocol.Object())
			assert.is_truthy(plain:match("\n2%. [^\n]*items_wishlist"))
			for _, text in ipairs({ plain, promptText("best_upgrade", { slot = "Ring 1" }) }) do
				assert.is_truthy(text:match("\n3%. Find candidates:\n   %- [^\n]*items_wishlist"))
			end
		end)

		it("best_upgrade gives the user a search to open, asks for the items they like and compares them, without prices", function()
			for _, args in ipairs({ McpProtocol.Object(), { slot = "Ring 1", budget = "2 divine" } }) do
				local text = promptText("best_upgrade", args)
				for step, parts in pairs({
					["\n   %- the trade site: ([^\n]*)"] = { "trade_query", "'link'", "ask them to open it and to paste the items they like" },
					["\n4%. ([^\n]*)"] = { "items_compare", "never recommend what stands under 'blocked'", "never estimate them", "knows no prices" },
					["\n5%. ([^\n]*)"] = { "The user buys on the trade site themselves." },
				}) do
					for _, part in ipairs(parts) do
						assert.is_truthy((text:match(step) or ""):find(part, 1, true), part)
					end
				end
			end
		end)

		it("puts the optional arguments in only when given", function()
			assert.is_nil(promptText("analyze_build", { focus = " " }):find("focusing", 1, true))
			local plain = promptText("best_upgrade", McpProtocol.Object())
			assert.is_nil(plain:find("maxPrice", 1, true))
			local text = promptText("best_upgrade", { slot = "Ring 1", budget = "2 divine" })
			assert.is_truthy(text:find("for the Ring 1 slot, spending at most 2 divine", 1, true))
			assert.is_truthy(text:find("'maxPrice'", 1, true))
			assert.is_truthy(promptText("party_setup", { support = "eNrtXQtz2zYS" }):find("eNrtXQtz2zYS", 1, true))
		end)
	end)
end)
