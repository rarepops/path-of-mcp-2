-- Path of Building
--
-- Module: MCP Settings Dialog
-- The "Local MCP server" dialog opened from Options: turn the server on or
-- off, choose its port, see its status and recent requests, and copy its
-- token or what ChatGPT, Claude Code or another client needs to connect.
--
local s_format = string.format

local LOG_LINES = 10

--- Open the dialog for an MCP server (Modules/McpServer).
return function(server)
	local controls = { }
	local enabled = server.enabled
	local port = server.port
	local width = 560

	controls.enabled = new("CheckBoxControl"):CheckBoxControl({ "TOPLEFT", nil, "TOPLEFT" }, { 200, 20, 20 }, "^7Enable MCP server:", function(state)
		enabled = state
	end)
	controls.enabled.state = enabled
	controls.enabled.tooltipText = "Lets MCP clients on this computer read and change the build open in Path of Building.\n"
		.. "Only connections from this computer that send the token below are accepted."

	controls.port = new("EditControl"):EditControl({ "TOPLEFT", nil, "TOPLEFT" }, { 200, 46, 80, 20 }, tostring(port), nil, "%D", 5, function(buf)
		port = tonumber(buf)
	end)
	controls.portLabel = new("LabelControl"):LabelControl({ "RIGHT", controls.port, "LEFT" }, { -4, 0, 0, 16 }, "^7Port:")
	controls.port.tooltipText = "1024 to 65535. The default is 49291."

	controls.status = new("LabelControl"):LabelControl({ "TOPLEFT", nil, "TOPLEFT" }, { 200, 74, 0, 16 }, function()
		return server:StatusText()
	end)
	controls.statusLabel = new("LabelControl"):LabelControl({ "RIGHT", controls.status, "LEFT" }, { -4, 0, 0, 16 }, "^7Status:")

	controls.token = new("LabelControl"):LabelControl({ "TOPLEFT", nil, "TOPLEFT" }, { 200, 100, 0, 16 }, function()
		return "^7" .. server:EnsureToken():sub(1, 8) .. "..."
	end)
	controls.tokenLabel = new("LabelControl"):LabelControl({ "RIGHT", controls.token, "LEFT" }, { -4, 0, 0, 16 }, "^7Token:")
	controls.copyToken = new("ButtonControl"):ButtonControl({ "TOPLEFT", nil, "TOPLEFT" }, { 290, 98, 90, 20 }, "Copy", function()
		Copy(server:EnsureToken())
	end)
	controls.newToken = new("ButtonControl"):ButtonControl({ "LEFT", controls.copyToken, "RIGHT" }, { 8, 0, 90, 20 }, "New token", function()
		server:NewToken()
		main:SaveSettings()
	end)
	controls.newToken.tooltipText = "Clients using the old token are refused until their configuration is updated."

	controls.copyChatGPT = new("ButtonControl"):ButtonControl({ "TOPLEFT", nil, "TOPLEFT" }, { 200, 126, 180, 20 }, "Copy for ChatGPT", function()
		Copy(server:UrlWithToken())
	end)
	controls.copyChatGPT.tooltipText = "Copies this server's address with the token in it, for apps that ask for an address (URL).\n"
		.. "In the ChatGPT desktop app: Settings, MCP servers, Add server, Streamable HTTP. Begin a chat after opening Path of Building.\n"
		.. "Do not post it anywhere: a program on this computer that has it can change your build."

	controls.copyClaudeCode = new("ButtonControl"):ButtonControl({ "LEFT", controls.copyChatGPT, "RIGHT" }, { 8, 0, 164, 20 }, "Copy for Claude Code", function()
		Copy(server:ClaudeCodeCommand())
	end)
	controls.copyClaudeCode.tooltipText = "Copies the line that adds this server to Claude Code, to paste in a terminal.\n"
		.. "It needs Node.js. Claude Code then stays connected while Path of Building is closed."

	controls.copyConfig = new("ButtonControl"):ButtonControl({ "TOPLEFT", nil, "TOPLEFT" }, { 200, 152, 180, 20 }, "Copy client configuration", function()
		Copy(server:ClientConfig())
	end)
	controls.copyConfig.tooltipText = "Copies a JSON configuration with this server's address and token,\n"
		.. "in the 'mcpServers' format most MCP clients read."

	controls.logLabel = new("LabelControl"):LabelControl({ "TOPLEFT", nil, "TOPLEFT" }, { 20, 184, 0, 16 }, function()
		return s_format("^7Recent requests (%d since start):", server.requestCount or 0)
	end)
	for i = 1, LOG_LINES do
		controls["log" .. i] = new("LabelControl"):LabelControl({ "TOPLEFT", nil, "TOPLEFT" }, { 28, 186 + i * 18, 0, 14 }, function()
			local entry = server.log and server.log[i]
			if not entry then
				return ""
			end
			local text = s_format("^8%s  %s%s", os.date("%H:%M:%S", entry.time), entry.ok and "^7" or "^1", entry.label)
			if entry.message and not entry.ok then
				text = text .. "^8 - " .. tostring(entry.message):gsub("\n", " "):sub(1, 60)
			end
			return text
		end)
	end

	local buttonY = 186 + (LOG_LINES + 1) * 18 + 12
	controls.save = new("ButtonControl"):ButtonControl({ "TOPLEFT", nil, "TOPLEFT" }, { width / 2 - 90, buttonY, 80, 20 }, "Save", function()
		server:Configure(enabled, port)
		main:SaveSettings()
		main:ClosePopup()
	end)
	controls.close = new("ButtonControl"):ButtonControl({ "TOPLEFT", nil, "TOPLEFT" }, { width / 2 + 10, buttonY, 80, 20 }, "Close", function()
		main:ClosePopup()
	end)
	main:OpenPopup(width, buttonY + 32, "Local MCP Server", controls, "save", nil, "close")
end
