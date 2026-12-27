#!/usr/bin/env node
// Path of MCP 2's connector: a stdio MCP server that Claude Code starts from the program folder (Copy for Claude Code in
// the Local MCP server dialog) and that the Claude desktop app runs as its extension (MCPB), packed as server/index.js.
//
// Path of Building's server speaks Streamable HTTP on 127.0.0.1. The connector reads one JSON-RPC message per line on
// stdin, posts it to Path of Building and writes the answer on stdout. While Path of Building is closed it answers what
// it can itself, partly from the last answers it remembers, so clients stay connected, and tells them when the lists
// change once it opens; app_start, its own tool, starts it. It has no dependencies: Node's own fetch, fs, child_process
// and readline.
//
// The port and token come from Path of Building's settings file, read again for every message, so a new
// token or port, or Path of Building started after the client, needs nothing from the user. POB_MCP_TOKEN and
// POB_MCP_PORT, when set, take precedence (portable copies whose settings live elsewhere).

"use strict";

const fs = require("fs");
const os = require("os");
const path = require("path");
const { execFileSync, spawn } = require("child_process");
const readline = require("readline");
const { isDeepStrictEqual } = require("util");

const MODERN_VERSION = "2026-07-28";
const META_VERSION = "io.modelcontextprotocol/protocolVersion";
const DEFAULT_PORT = 49291;
const APP = "Path of MCP 2";
const HOW_TO_ENABLE = `open Options > Local MCP server > Configure..., tick Enable MCP server and click Save`;
const LISTS = ["tools/list", "prompts/list"];
// How often the connector looks for Path of Building while it is away.
const CHECK_MS = 2000;
// The program's exe: an installed or portable copy's, and a copy of the repository's (its braces are part of the name).
const EXE_NAMES = ["Path of Building-PoE2.exe", "Path{space}of{space}Building-PoE2.exe"];
// The connector's own tool: a closed Path of Building cannot offer it.
const APP_START = {
	name: "app_start",
	title: "Start Path of Building",
	description: "Starts Path of Building when it is closed and waits until its tools can be used. Does nothing when it is open.",
	inputSchema: { type: "object", properties: {}, additionalProperties: false },
	annotations: { readOnlyHint: false, destructiveHint: false, idempotentHint: true, openWorldHint: false },
};

// The exe to start in the folder the settings name, or undefined: app_start is offered only where there is one, and
// starts nothing else. Looked for here: Lua's io.open does not find a folder with letters outside the system's code page.
function programExe(folder) {
	if (process.platform === "win32" && folder) {
		return EXE_NAMES.map((name) => path.join(folder, name)).find((exe) => fs.existsSync(exe));
	}
}

// Who can start a closed program: app_start first, when the client has it.
function howToStart(exe) {
	return exe ? "Call app_start to start it, or ask the user to start it" : "Ask the user to start it";
}

// The answer to initialize while Path of Building has never been reached.
function closedInitialize(exe) {
	return {
		protocolVersion: "2025-11-25",
		capabilities: { tools: { listChanged: true }, prompts: { listChanged: true } },
		serverInfo: { name: "path-of-building-poe2", title: "Path of Building (PoE2)", version: "closed" },
		instructions: `${APP} (Path of Building for Path of Exile 2) is closed, so its tools are not listed yet. ${howToStart(exe)}; the tools appear a few seconds later.`,
	};
}

// A program of Windows' own, by its full path: by name alone, Node looks in the current folder first, which for a client
// may be a project folder that somebody else made.
function windowsProgram(...parts) {
	return path.join(process.env.SystemRoot || "C:\\Windows", ...parts);
}

// The user's Documents folder as Windows has it (it may be moved, to OneDrive for example), else ~/Documents.
let documents;
function documentsFolder() {
	if (documents === undefined) {
		documents = path.join(os.homedir(), "Documents");
		if (process.platform === "win32") {
			try {
				const out = execFileSync(windowsProgram("System32", "reg.exe"), ["query", "HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\User Shell Folders", "/v", "Personal"],
					{ encoding: "utf8", windowsHide: true, timeout: 5000 });
				const match = out.match(/Personal\s+REG_(?:EXPAND_)?SZ\s+(.+)/);
				if (match) {
					documents = match[1].trim().replace(/%([^%]+)%/g, (whole, name) => process.env[name] ?? whole);
				}
			} catch {
				// keep ~/Documents
			}
		}
	}
	return documents;
}

// A user_config value: its ${HOME}, ${DOCUMENTS} and ${DESKTOP} filled in, as the manifest spec has them. Empty, or
// with a placeholder Claude Desktop left unfilled, counts as not set.
function setting(name) {
	let value = process.env[name];
	if (value === undefined || value === "") {
		return undefined;
	}
	value = value
		.replace(/\$\{DOCUMENTS\}/g, () => documentsFolder())
		.replace(/\$\{HOME\}/g, () => os.homedir())
		.replace(/\$\{DESKTOP\}/g, () => path.join(os.homedir(), "Desktop"));
	return value.includes("${") ? undefined : value;
}

function decodeXml(value) {
	return value
		.replace(/&quot;/g, "\"")
		.replace(/&apos;/g, "'")
		.replace(/&lt;/g, "<")
		.replace(/&gt;/g, ">")
		.replace(/&amp;/g, "&");
}

// The McpServer element's attributes, or undefined when the file or the element is not there.
function readServerSettings(file) {
	let text;
	try {
		text = fs.readFileSync(file, "utf8");
	} catch {
		return undefined;
	}
	const element = text.match(/<McpServer\b([^>]*)>/);
	if (!element) {
		return { file, found: false };
	}
	const attributes = { file, found: true };
	for (const [, name, value] of element[1].matchAll(/([A-Za-z_][\w.-]*)\s*=\s*"([^"]*)"/g)) {
		attributes[name] = decodeXml(value);
	}
	return attributes;
}

// The Settings.xml of a program folder that keeps its own settings: a portable copy or a copy of the repository, which
// holds Launch.lua and no installed.cfg, as Path of Building tells them apart (Modules/Main.lua).
function portableSettings(folder) {
	if (fs.existsSync(path.join(folder, "Launch.lua")) && !fs.existsSync(path.join(folder, "installed.cfg"))) {
		return path.join(folder, "Settings.xml");
	}
}

// The settings file to read: the one configured, else that of the program folder the connector is in when it keeps its
// own, else the installed copy's, else the official one next to it (an installed copy reads it until it saves its own).
function settingsFiles() {
	const configured = setting("POB_SETTINGS_FILE") || portableSettings(path.dirname(__dirname))
		|| path.join(documentsFolder(), "Path of Building (PoE2)", "Settings-MCP.xml");
	if (path.basename(configured).toLowerCase() === "settings-mcp.xml") {
		return [configured, path.join(path.dirname(configured), "Settings.xml")];
	}
	return [configured];
}

// Where to send messages, with which token and what to say when it is refused, or an explanation of what is missing; the
// port and the program's folder either way.
function target() {
	const tokenOverride = setting("POB_MCP_TOKEN");
	const portOverride = setting("POB_MCP_PORT");
	let server;
	for (const file of settingsFiles()) {
		server = readServerSettings(file);
		if (server && server.found) {
			break;
		}
	}
	const token = tokenOverride || (server && server.token);
	const port = Number(portOverride || (server && server.port) || DEFAULT_PORT);
	// Not with a token or port given by hand: the file found may then be another copy's, and its exe the wrong one.
	const folder = tokenOverride || portOverride ? undefined : server && server.folder;
	if (!token) {
		const where = server ? server.file : settingsFiles().join(" or ");
		return {
			port,
			folder,
			problem: `No MCP server token found in ${where}. To set one up, in ${APP}, ${HOW_TO_ENABLE}. ` +
				"In the Claude desktop app, choose a portable copy's Settings.xml in the extension's settings.",
		};
	}
	if (server && server.found && server.enabled === "false" && !tokenOverride) {
		return { port, folder, problem: `The MCP server is turned off in ${APP}. To turn it on, ${HOW_TO_ENABLE}.` };
	}
	const refused = tokenOverride
		? `${APP} refused the token in the extension's settings. Ask the user to correct it, or to clear it: it is then read from ${APP}'s settings file.`
		: `${APP} refused the token in ${server.file}. If the user just made a new one, try again. Otherwise another copy of ${APP} is open, ` +
			"with settings of its own: ask them to close it and start the one these settings belong to.";
	return { url: `http://127.0.0.1:${port}/mcp`, token, port, folder, refused };
}

// Header values must be ASCII; others travel as "=?base64?...?=", as the server decodes them.
function headerValue(value) {
	return /^[\x20-\x7e]*$/.test(value) ? value : `=?base64?${Buffer.from(value, "utf8").toString("base64")}?=`;
}

let negotiatedVersion;

// The protocol version a 2026-07-28 request carries in its _meta; undefined for other messages.
function metaVersion(message) {
	const version = message.params?._meta?.[META_VERSION];
	return typeof version === "string" ? version : undefined;
}

// The HTTP headers a message needs: the protocol version once initialize has settled it, or, for
// 2026-07-28, the ones that mirror the body.
function headersFor(message, token) {
	const headers = {
		"Content-Type": "application/json",
		Accept: "application/json, text/event-stream",
		Authorization: `Bearer ${token}`,
	};
	const modern = metaVersion(message);
	if (modern) {
		headers["MCP-Protocol-Version"] = modern;
		if (typeof message.method === "string") {
			headers["Mcp-Method"] = message.method;
		}
		if ((message.method === "tools/call" || message.method === "prompts/get") && typeof message.params.name === "string") {
			headers["Mcp-Name"] = headerValue(message.params.name);
		}
	} else if (message.method !== "initialize" && negotiatedVersion) {
		headers["MCP-Protocol-Version"] = negotiatedVersion;
	}
	return headers;
}

function rpcError(id, message, code = -32000) {
	return { jsonrpc: "2.0", id, error: { code, message } };
}

function rpcResult(id, result) {
	return { jsonrpc: "2.0", id, result };
}

function toolResult(text, isError) {
	return { content: [{ type: "text", text }], ...(isError && { isError }) };
}

// Whether the tool list the client was last given lacks app_start, the program not having said yet where it is.
let missesAppStart = false;

// A tool list as the client gets it: app_start last, when there is an exe for it to start. Never remembered or compared.
function withAppStart(result, exe) {
	missesAppStart = !exe;
	return exe && result.tools ? { ...result, tools: [...result.tools, APP_START] } : result;
}

// Every JSON-RPC message in an HTTP response body: JSON, or the data lines of an event stream.
function messagesIn(contentType, body) {
	if (!body.trim()) {
		return [];
	}
	if (/text\/event-stream/i.test(contentType || "")) {
		const messages = [];
		for (const event of body.split(/\r?\n\r?\n/)) {
			const data = event.split(/\r?\n/).filter((line) => line.startsWith("data:")).map((line) => line.slice(5).trimStart()).join("\n");
			if (data) {
				messages.push(JSON.parse(data));
			}
		}
		return messages;
	}
	const parsed = JSON.parse(body);
	return Array.isArray(parsed) ? parsed : [parsed];
}

// The last answers Path of Building gave to initialize and the lists, for each port, kept for when it is closed. Only a
// cache: a file that is missing, unreadable or broken remembers nothing.
function memoryFile(port) {
	return path.join(os.tmpdir(), `path-of-mcp-2-${port}.json`);
}

function remembered(port) {
	try {
		const answers = JSON.parse(fs.readFileSync(memoryFile(port), "utf8"));
		return answers && typeof answers === "object" ? answers : {};
	} catch {
		return {};
	}
}

// Written only when an answer differs, to a temporary name that is then renamed: several clients may run a connector.
function remember(port, method, result) {
	const answers = remembered(port);
	if (isDeepStrictEqual(answers[method], result)) {
		return;
	}
	const file = memoryFile(port);
	const temporary = `${file}.${process.pid}`;
	try {
		fs.writeFileSync(temporary, JSON.stringify({ ...answers, [method]: result }));
		fs.renameSync(temporary, file);
	} catch (err) {
		process.stderr.write(`[pob-mcp] cannot write ${file}: ${err.message}\n`);
		fs.rm(temporary, { force: true }, () => { });
	}
}

// Path of Building says its lists never change. For the client they do, as soon as Path of Building opens, so the answer
// to initialize says so for each kind it has.
function withListChanged(result) {
	const capabilities = { ...result.capabilities };
	for (const kind of ["tools", "prompts"]) {
		if (capabilities[kind]) {
			capabilities[kind] = { ...capabilities[kind], listChanged: true };
		}
	}
	return { ...result, capabilities };
}

// The version initialize settled goes in the header of every later message.
function settle(result) {
	if (typeof result.protocolVersion === "string") {
		negotiatedVersion = result.protocolVersion;
	}
}

// The lists the client was last given, by method.
const given = {};

// What a 2025-11-25 request gets while Path of Building is away, from memory where there is some; undefined for a
// request only Path of Building can answer.
function answerWhileClosed(port, method, why, exe) {
	if (method === "initialize") {
		const result = remembered(port).initialize || closedInitialize(exe);
		settle(result);
		return result;
	}
	if (LISTS.includes(method)) {
		given[method] = remembered(port)[method] || { [method.split("/")[0]]: [] };
		return method === "tools/list" ? withAppStart(given[method], exe) : given[method];
	}
	if (method === "tools/call") {
		return toolResult(why, true);
	}
}

// The start of a program that has not answered since: when, and its promise, so that calls at once or within the minute
// share it.
let lastStart;

// Post one message to Path of Building. Gives the port and the exe app_start would start, and either the replies, when
// Path of Building took the message and answered in JSON-RPC, or why not, in words for the user (with the detail for
// stderr and the error's code when nothing answered). A signal gives up on it.
async function deliver(message, fetchImpl, signal) {
	const where = target();
	const { port } = where;
	const exe = programExe(where.folder);
	if (where.problem) {
		return { port, exe, why: where.problem };
	}
	let response;
	let body;
	try {
		response = await fetchImpl(where.url, { method: "POST", headers: headersFor(message, where.token), body: JSON.stringify(message), signal });
		body = await response.text();
	} catch (err) {
		return {
			port,
			exe,
			why: `${APP} is closed. ${howToStart(exe)}, then try again. If it is open, its MCP server is off: in ${APP}, ${HOW_TO_ENABLE}.`,
			detail: `${where.url}: ${err && err.cause ? err.cause.code || err.cause.message : err}`,
			code: err?.cause?.code,
		};
	}
	// A program that answers is started: once it is closed again, app_start starts it at once.
	lastStart = undefined;
	if (response.status === 401) {
		return { port, exe, why: where.refused };
	}
	try {
		return { port, exe, replies: messagesIn(response.headers.get("content-type"), body) };
	} catch {
		return { port, exe, why: `${APP} answered with HTTP ${response.status} and a body that is not JSON-RPC.` };
	}
}

// Set when a message could not be delivered: the connector then looks for Path of Building until it answers.
let away = false;

// How often app_start looks whether Path of Building answers, how long it waits for that, how soon after a start it does
// not start the program again, and how long it waits for a client to ask for the tools it was told of. Tests shorten them.
const appStartTimes = { lookMs: 500, waitMs: 60000, againMs: 60000, listMs: 3000 };

// Start the program as a click on its exe would, through the shell: as a child of the connector it would be closed
// together with the AI client. The path is quoted here, and passed as it is: explorer.exe splits an unquoted one at
// commas and equals signs, and Node quotes only a path with spaces. A Windows path holds no quote.
function startProgram(exe) {
	return new Promise((resolve, reject) => {
		const child = spawn(windowsProgram("explorer.exe"), [`"${exe}"`], { detached: true, stdio: "ignore", windowsVerbatimArguments: true });
		child.once("error", reject);
		child.once("spawn", resolve);
		child.unref();
	});
}

// app_start, which the connector does itself: a call never reaches Path of Building. Its waits do not keep the connector
// running once the client is gone.
async function appStart(fetchImpl, write) {
	// No time limit: a program busy with a long calculation answers late.
	const first = await deliver({ jsonrpc: "2.0", id: "pob-mcp ping", method: "ping" }, fetchImpl);
	if (first.replies) {
		return toolResult(`${APP} is already open.`);
	}
	// Only a refused connection says it is closed. Starting one that is open but fails would give a second copy.
	const refused = first.code === "ECONNREFUSED";
	if (!refused || !first.exe) {
		return toolResult(first.detail && !refused ? `${APP} did not answer (${first.detail}), so it was not started.` : first.why, true);
	}
	// As after any message that found it closed: the client is told of lists that changed, an update's for example.
	away = true;
	if (!lastStart || Date.now() - lastStart.at >= appStartTimes.againMs) {
		lastStart = { at: Date.now(), done: startProgram(first.exe) };
	}
	try {
		await lastStart.done;
	} catch (err) {
		lastStart = undefined;
		return toolResult(`${APP} could not be started: ${err.message}`, true);
	}
	const pause = () => new Promise((resolve) => setTimeout(resolve, appStartTimes.lookMs).unref());
	const end = Date.now() + appStartTimes.waitMs;
	while (Date.now() < end) {
		await pause();
		// The watcher's look, not a ping: the client is told of the tools before it gets this answer.
		const list = given["tools/list"];
		const told = await check(write, AbortSignal.timeout(Math.max(0, end - Date.now())));
		if (told) {
			away = false;
			// And has them: a client that was told asks for the list at once, and goes on as soon as this answer is there.
			const listEnd = Date.now() + appStartTimes.listMs;
			while (told.includes("tools/list") && given["tools/list"] === list && Date.now() < listEnd) {
				await pause();
			}
			return toolResult(`${APP} is open. app_status tells which build it shows.`);
		}
	}
	return toolResult(`${APP} was started, but its MCP server has not answered. Ask the user to look at its window: an update or a dialog may be waiting.`, true);
}

// Send one message to Path of Building; returns the messages to write back (none for a notification).
async function forward(message, fetchImpl = fetch, write) {
	const isRequest = message && typeof message === "object" && message.method !== undefined && message.id !== undefined;
	const method = isRequest ? message.method : undefined;
	// Refusing discovery makes clients that know both protocol eras open with initialize (2025-11-25), where a stdio
	// server may send list-changed notifications without a subscription.
	if (method === "server/discover") {
		return [rpcError(message.id, `Method not found: ${method}`, -32601)];
	}
	if (method === "ping") {
		return [rpcResult(message.id, {})];
	}
	// 2026-07-28 requests are only passed on: never remembered, nor answered in Path of Building's place.
	const legacy = isRequest && metaVersion(message) === undefined;
	if (legacy && method === "tools/call" && message.params?.name === APP_START.name) {
		return [rpcResult(message.id, await appStart(fetchImpl, write))];
	}
	const { port, exe, replies, why, detail } = await deliver(message, fetchImpl);
	if (replies) {
		const reply = legacy && (method === "initialize" || LISTS.includes(method))
			&& replies.find((each) => each.id === message.id && each.result);
		if (reply) {
			if (method === "initialize") {
				reply.result = withListChanged(reply.result);
				settle(reply.result);
			} else {
				given[method] = reply.result;
			}
			remember(port, method, reply.result);
			if (method === "tools/list") {
				reply.result = withAppStart(reply.result, exe);
			}
		}
		return replies;
	}
	if (detail) {
		process.stderr.write(`[pob-mcp] ${detail}\n`);
	}
	away = true;
	if (!isRequest) {
		return [];
	}
	const result = legacy && answerWhileClosed(port, method, why, exe);
	// The words above name app_start, but the client's list may be older than the folder in the settings: it is told of
	// the tool before this answer, once.
	if (legacy && detail && exe && missesAppStart) {
		missesAppStart = false;
		write({ jsonrpc: "2.0", method: "notifications/tools/list_changed" });
	}
	return [result ? rpcResult(message.id, result) : rpcError(message.id, why)];
}

// Ask Path of Building for both lists. Once it answers both, remember them and tell the client of each list it was given
// that differs. Returns the lists it told of, or undefined when it did not answer. Writes nothing to stderr then: that
// would fill the log. A signal gives up on it.
async function check(write, signal) {
	const answers = [];
	for (const method of LISTS) {
		const id = `pob-mcp ${method}`;
		const { port, replies } = await deliver({ jsonrpc: "2.0", id, method }, fetch, signal);
		const reply = replies && replies.find((each) => each.id === id);
		if (!reply) {
			return undefined;
		}
		answers.push({ port, method, result: reply.result });
	}
	const told = [];
	for (const { port, method, result } of answers) {
		if (!result) {
			continue;
		}
		remember(port, method, result);
		if (given[method] && !isDeepStrictEqual(given[method], result)) {
			write({ jsonrpc: "2.0", method: `notifications/${method.split("/")[0]}/list_changed` });
			told.push(method);
		}
	}
	return told;
}

// While away, look every CHECK_MS, one check at a time. The timer does not keep the process running once stdin closes.
let nextCheck;
function watch(write) {
	if (!away || nextCheck) {
		return;
	}
	nextCheck = setTimeout(async () => {
		try {
			// No look when app_start has seen it answer meanwhile: the client is told already.
			away = away && !(await check(write));
		} catch (err) {
			process.stderr.write(`[pob-mcp] ${err.stack || err}\n`);
		}
		nextCheck = undefined;
		watch(write);
	}, CHECK_MS).unref();
}

async function handleLine(line, write) {
	if (!line.trim()) {
		return;
	}
	let message;
	try {
		message = JSON.parse(line);
	} catch {
		write(rpcError(null, "Parse error: the line is not JSON", -32700));
		return;
	}
	if (Array.isArray(message)) {
		const replies = [];
		for (const item of message) {
			replies.push(...(await forward(item, fetch, write)));
		}
		if (replies.length) {
			write(replies);
		}
	} else {
		for (const reply of await forward(message, fetch, write)) {
			write(reply);
		}
	}
	watch(write);
}

function main() {
	if (typeof fetch !== "function") {
		process.stderr.write(`[pob-mcp] the connector needs Node.js 18 or later; this is ${process.versions.node}\n`);
		process.exitCode = 1;
		return;
	}
	const files = settingsFiles();
	process.stderr.write(`[pob-mcp] connector started (Node ${process.versions.node}); settings: ${files.join(" or ")}\n`);
	const write = (value) => process.stdout.write(JSON.stringify(value) + "\n");
	const lines = readline.createInterface({ input: process.stdin, crlfDelay: Infinity });
	// Messages are handled concurrently: a long tool call does not hold up a quick one.
	lines.on("line", (line) => {
		handleLine(line, write).catch((err) => process.stderr.write(`[pob-mcp] ${err && err.stack ? err.stack : err}\n`));
	});
	lines.on("close", () => process.exitCode = 0);
}

// Claude Desktop may start the connector in a way where require.main is not this module (a utility process),
// so it always runs, except when the tests load it for its functions.
if (process.env.POB_MCP_BRIDGE_TEST !== "1") {
	main();
}

module.exports = { portableSettings, readServerSettings, target, headersFor, messagesIn, forward, handleLine, main, appStartTimes, _reset: () => { negotiatedVersion = undefined; } };
