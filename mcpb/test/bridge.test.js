// Tests for the connector (src/Modules/McpConnector.js), the stdio server that Claude Code starts and the Claude
// desktop app runs as its extension: node --test mcpb/test
"use strict";

const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("fs");
const http = require("http");
const os = require("os");
const path = require("path");
const { spawn } = require("child_process");

const BRIDGE = path.join(__dirname, "..", "..", "src", "Modules", "McpConnector.js");

// A stand-in for Path of Building's server: answers as McpProtocol does, and keeps what it received.
function fakePob(handler, port = 0) {
	const received = [];
	const server = http.createServer((req, res) => {
		let body = "";
		req.on("data", (chunk) => body += chunk);
		req.on("end", () => {
			const message = JSON.parse(body);
			received.push({ headers: req.headers, message });
			handler(req, res, message);
		});
	});
	return new Promise((resolve) => server.listen(port, "127.0.0.1", () => resolve({ server, received, port: server.address().port })));
}

// Close a stand-in, its open connections too, as closing Path of Building does.
function closePob(pob) {
	return new Promise((resolve) => {
		pob.server.close(resolve);
		pob.server.closeAllConnections();
	});
}

// A port nothing listens on.
async function freePort() {
	const pob = await fakePob(standardHandler);
	await closePob(pob);
	return pob.port;
}

function json(res, value, status = 200) {
	res.writeHead(status, { "Content-Type": "application/json" });
	res.end(JSON.stringify(value));
}

function standardHandler(req, res, message) {
	if (req.headers.authorization !== "Bearer secret") {
		return json(res, { jsonrpc: "2.0", id: null, error: { code: -32600, message: "missing or wrong bearer token" } }, 401);
	}
	if (message.id === undefined) {
		res.writeHead(202);
		return res.end();
	}
	if (message.method === "initialize") {
		return json(res, { jsonrpc: "2.0", id: message.id, result: { protocolVersion: "2025-11-25", capabilities: { tools: {} }, serverInfo: { name: "path-of-building-poe2" } } });
	}
	return json(res, { jsonrpc: "2.0", id: message.id, result: { echo: message.method } });
}

const INITIALIZE = { protocolVersion: "2025-11-25", capabilities: {} };
const MODERN_META = { "io.modelcontextprotocol/protocolVersion": "2026-07-28", "io.modelcontextprotocol/clientCapabilities": {} };
const TOOL = { name: "tree_get", description: "Read the passive tree", inputSchema: { type: "object" } };
const PROMPT = { name: "analyze_build", description: "Analyse the build", arguments: [] };

// A stand-in with one tool and one prompt, which says, as Path of Building does, that its lists never change.
function listingHandler(req, res, message) {
	const results = {
		initialize: {
			protocolVersion: "2025-11-25",
			capabilities: { tools: { listChanged: false }, prompts: { listChanged: false } },
			serverInfo: { name: "path-of-building-poe2" },
			instructions: "real",
		},
		"tools/list": { tools: [TOOL] },
		"prompts/list": { prompts: [PROMPT] },
	};
	if (message.id === undefined) {
		res.writeHead(202);
		return res.end();
	}
	return json(res, { jsonrpc: "2.0", id: message.id, result: results[message.method] ?? { content: [] } });
}

// A new temporary folder, removed when the tests end.
const folders = [];
function newFolder() {
	folders.push(fs.mkdtempSync(path.join(os.tmpdir(), "pob-mcp-")));
	return folders.at(-1);
}
test.after(() => folders.forEach((folder) => fs.rmSync(folder, { recursive: true, force: true, maxRetries: 5 })));

function settingsFolder(content, name = "Settings-MCP.xml") {
	const folder = newFolder();
	if (content !== undefined) {
		fs.writeFileSync(path.join(folder, name), content);
	}
	return folder;
}

function settings(port, extra = "") {
	return `<?xml version="1.0" encoding="UTF-8"?>\n<PathOfBuilding2>\n<Mode mode="LIST"/>\n<McpServer enabled="true" port="${port}" token="secret"${extra}/>\n</PathOfBuilding2>\n`;
}

// The temporary folder of a connector, where it remembers Path of Building's answers: never this computer's own.
function tempEnv(folder = settingsFolder()) {
	return { TEMP: folder, TMP: folder, TMPDIR: folder };
}

function spawnBridge(env, script = BRIDGE) {
	return spawn(process.execPath, [script], { env: { ...process.env, POB_MCP_BRIDGE_TEST: "", ...tempEnv(), ...env } });
}

async function until(condition, what, ms = 5000) {
	const end = Date.now() + ms;
	while (!condition()) {
		assert.ok(Date.now() < end, `waited ${ms} ms for ${what}`);
		await new Promise((resolve) => setTimeout(resolve, 20));
	}
}

// A connector left running, as a client runs it: ask() sends a request and gives its reply, tell() sends a notification,
// out holds every message it wrote, and stop() closes stdin and waits for it to exit, which fails if a timer keeps it
// running.
function connect(env, script) {
	const child = spawnBridge(env, script);
	const out = [];
	let buffer = "";
	let id = 0;
	child.stdout.setEncoding("utf8");
	child.stdout.on("data", (chunk) => {
		const lines = (buffer + chunk).split("\n");
		buffer = lines.pop();
		out.push(...lines.map((line) => JSON.parse(line)));
	});
	return {
		out,
		stderr: child.stderr.setEncoding("utf8"),
		async ask(method, params) {
			const request = { jsonrpc: "2.0", id: ++id, method, params };
			child.stdin.write(JSON.stringify(request) + "\n");
			const reply = () => out.find((message) => message.id === request.id);
			await until(reply, `the reply to ${method}`);
			return reply();
		},
		tell(method) {
			child.stdin.write(JSON.stringify({ jsonrpc: "2.0", method }) + "\n");
		},
		async stop() {
			child.stdin.end();
			try {
				await until(() => child.exitCode !== null, "the connector to exit once stdin closed");
			} finally {
				child.kill();
			}
		},
	};
}

// Run the bridge as Claude Desktop does: one JSON-RPC message per line in, one per line out.
function runBridge(env, lines, expected) {
	return new Promise((resolve, reject) => {
		const child = spawnBridge(env);
		const out = [];
		let buffer = "";
		const timer = setTimeout(() => { child.kill(); reject(new Error("bridge timed out; got " + JSON.stringify(out))); }, 10000);
		child.stdout.on("data", (chunk) => {
			buffer += chunk;
			let index;
			while ((index = buffer.indexOf("\n")) >= 0) {
				out.push(JSON.parse(buffer.slice(0, index)));
				buffer = buffer.slice(index + 1);
				if (out.length === expected) {
					clearTimeout(timer);
					child.stdin.end();
					child.kill();
					resolve(out);
				}
			}
		});
		for (const line of lines) {
			child.stdin.write(JSON.stringify(line) + "\n");
		}
	});
}

test("finds the port and token in the installed copy's settings and carries the negotiated version", async () => {
	const pob = await fakePob(standardHandler);
	const folder = settingsFolder(settings(pob.port));
	const run = connect({ POB_SETTINGS_FILE: path.join(folder, "Settings-MCP.xml") });
	try {
		assert.equal((await run.ask("initialize", INITIALIZE)).result.protocolVersion, "2025-11-25");
		run.tell("notifications/initialized");
		await until(() => pob.received.length === 2, "the notification to arrive");
		assert.equal((await run.ask("tools/list", {})).result.echo, "tools/list");
		assert.equal(run.out.length, 2);
		assert.equal(pob.received[0].headers["mcp-protocol-version"], undefined);
		assert.equal(pob.received[2].headers["mcp-protocol-version"], "2025-11-25");
		assert.equal(pob.received[2].headers.authorization, "Bearer secret");
	} finally {
		await run.stop();
		pob.server.close();
	}
});

test("reads the official Settings.xml beside it until the installed copy has saved its own", async () => {
	const pob = await fakePob(standardHandler);
	const folder = settingsFolder(settings(pob.port), "Settings.xml");
	try {
		const [reply] = await runBridge({ POB_SETTINGS_FILE: path.join(folder, "Settings-MCP.xml") },
			[{ jsonrpc: "2.0", id: 7, method: "initialize", params: { protocolVersion: "2025-11-25", capabilities: {} } }], 1);
		assert.equal(reply.id, 7);
		assert.equal(reply.result.protocolVersion, "2025-11-25");
	} finally {
		pob.server.close();
	}
});

test("mirrors a 2026-07-28 request's version, method and name in headers, base64 for non-ASCII names", async () => {
	const pob = await fakePob(standardHandler);
	const folder = settingsFolder(settings(pob.port));
	try {
		const meta = { "io.modelcontextprotocol/protocolVersion": "2026-07-28", "io.modelcontextprotocol/clientCapabilities": {} };
		await runBridge({ POB_SETTINGS_FILE: path.join(folder, "Settings-MCP.xml") },
			[{ jsonrpc: "2.0", id: 3, method: "tools/call", params: { name: "tree_get", arguments: {}, _meta: meta } },
				{ jsonrpc: "2.0", id: 4, method: "prompts/get", params: { name: "préço", _meta: meta } }], 2);
		const byId = Object.fromEntries(pob.received.map((r) => [r.message.id, r.headers]));
		assert.equal(byId[3]["mcp-protocol-version"], "2026-07-28");
		assert.equal(byId[3]["mcp-method"], "tools/call");
		assert.equal(byId[3]["mcp-name"], "tree_get");
		assert.equal(byId[4]["mcp-name"], "=?base64?" + Buffer.from("préço").toString("base64") + "?=");
	} finally {
		pob.server.close();
	}
});

test("says how to start Path of Building when nothing answers, and stays quiet for notifications", async () => {
	const folder = settingsFolder(settings(await freePort()));
	const replies = await runBridge({ POB_SETTINGS_FILE: path.join(folder, "Settings-MCP.xml") },
		[{ jsonrpc: "2.0", method: "notifications/initialized" },
			{ jsonrpc: "2.0", id: 9, method: "tools/call", params: { name: "tree_get", arguments: {} } },
			{ jsonrpc: "2.0", id: 10, method: "prompts/get", params: { name: "analyze_build" } }], 2);
	const byId = Object.fromEntries(replies.map((reply) => [reply.id, reply]));
	assert.equal(byId[9].result.isError, true);
	assert.match(byId[9].result.content[0].text, /Path of MCP 2 is closed\. Ask the user to start it/);
	assert.match(byId[9].result.content[0].text, /Enable MCP server/);
	assert.equal(byId[10].error.code, -32000);
	assert.match(byId[10].error.message, /is closed/);
});

test("explains a server turned off, a missing settings file and a refused token", async () => {
	const call = { method: "tools/call", params: { name: "tree_get", arguments: {} } };
	const why = (reply) => {
		assert.equal(reply.result.isError, true);
		return reply.result.content[0].text;
	};
	const off = settingsFolder(settings(await freePort()).replace('enabled="true"', 'enabled="false"'));
	let [reply] = await runBridge({ POB_SETTINGS_FILE: path.join(off, "Settings-MCP.xml") }, [{ jsonrpc: "2.0", id: 1, ...call }], 1);
	assert.match(why(reply), /turned off/);

	const missing = settingsFolder();
	[reply] = await runBridge({ POB_SETTINGS_FILE: path.join(missing, "Settings-MCP.xml") }, [{ jsonrpc: "2.0", id: 2, ...call }], 1);
	assert.match(why(reply), /No MCP server token found/);
	assert.match(why(reply), /In the Claude desktop app/);

	const pob = await fakePob(standardHandler);
	try {
		const wrong = settingsFolder(settings(pob.port).replace('token="secret"', 'token="old"'));
		[reply] = await runBridge({ POB_SETTINGS_FILE: path.join(wrong, "Settings-MCP.xml") }, [{ jsonrpc: "2.0", id: 3, ...call }], 1);
		assert.match(why(reply), /refused the token/);
		assert.ok(why(reply).includes(path.join(wrong, "Settings-MCP.xml")), why(reply));
		assert.match(why(reply), /another copy/);
		[reply] = await runBridge({ POB_SETTINGS_FILE: path.join(wrong, "Settings-MCP.xml"), POB_MCP_TOKEN: "typed" }, [{ jsonrpc: "2.0", id: 4, ...call }], 1);
		assert.match(why(reply), /refused the token in the extension's settings/);
	} finally {
		pob.server.close();
	}
});

test("takes the token and port from the extension's settings when given, over the file", async () => {
	const pob = await fakePob(standardHandler);
	const folder = settingsFolder(settings(1, "").replace('token="secret"', 'token="old"'));
	try {
		const [reply] = await runBridge({ POB_SETTINGS_FILE: path.join(folder, "Settings-MCP.xml"), POB_MCP_TOKEN: "secret", POB_MCP_PORT: String(pob.port) },
			[{ jsonrpc: "2.0", id: 5, method: "tools/list" }], 1);
		assert.equal(reply.result.echo, "tools/list");
	} finally {
		pob.server.close();
	}
});

test("treats placeholders Claude Desktop left unfilled as not set", async () => {
	const pob = await fakePob(standardHandler);
	const folder = settingsFolder(settings(pob.port));
	try {
		const [reply] = await runBridge({ POB_SETTINGS_FILE: path.join(folder, "Settings-MCP.xml"), POB_MCP_TOKEN: "${user_config.token}", POB_MCP_PORT: "" },
			[{ jsonrpc: "2.0", id: 6, method: "tools/list" }], 1);
		assert.equal(reply.result.echo, "tools/list");
	} finally {
		pob.server.close();
	}
});

test("fills in ${DOCUMENTS} in the settings path, as Claude Desktop may pass it unfilled", async () => {
	const pob = await fakePob(standardHandler);
	const home = newFolder();
	fs.mkdirSync(path.join(home, "Docs", "Path of Building (PoE2)"), { recursive: true });
	fs.writeFileSync(path.join(home, "Docs", "Path of Building (PoE2)", "Settings-MCP.xml"), settings(pob.port));
	try {
		const [reply] = await runBridge({ POB_SETTINGS_FILE: "${HOME}/Docs/Path of Building (PoE2)/Settings-MCP.xml", USERPROFILE: home, HOME: home },
			[{ jsonrpc: "2.0", id: 8, method: "tools/list" }], 1);
		assert.equal(reply.result.echo, "tools/list");
	} finally {
		pob.server.close();
	}
});

test("reads replies sent as an event stream", () => {
	process.env.POB_MCP_BRIDGE_TEST = "1";
	const { messagesIn } = require(BRIDGE);
	const body = 'event: message\ndata: {"jsonrpc":"2.0","id":1,"result":{}}\n\nevent: message\ndata: {"jsonrpc":"2.0","method":"notifications/progress"}\n\n';
	const messages = messagesIn("text/event-stream", body);
	assert.equal(messages.length, 2);
	assert.equal(messages[0].id, 1);
	assert.deepEqual(messagesIn("application/json", ""), []);
});

test("answers ping itself, and server/discover as a server that starts with initialize", async () => {
	const folder = settingsFolder(settings(await freePort()));
	const run = connect({ POB_SETTINGS_FILE: path.join(folder, "Settings-MCP.xml") });
	try {
		assert.deepEqual((await run.ask("ping")).result, {});
		assert.equal((await run.ask("server/discover", { _meta: MODERN_META })).error.code, -32601);
	} finally {
		await run.stop();
	}
});

test("gives the answers it remembers while Path of Building is closed", async () => {
	const pob = await fakePob(listingHandler);
	const folder = settingsFolder(settings(pob.port));
	const env = { POB_SETTINGS_FILE: path.join(folder, "Settings-MCP.xml"), ...tempEnv() };
	const announced = (reply) => [reply.result.capabilities.tools.listChanged, reply.result.capabilities.prompts.listChanged];
	const first = connect(env);
	try {
		assert.deepEqual(announced(await first.ask("initialize", INITIALIZE)), [true, true]);
		await first.ask("tools/list");
		await first.ask("prompts/list");
	} finally {
		await first.stop();
		await closePob(pob);
	}
	const second = connect(env);
	try {
		const initialized = await second.ask("initialize", INITIALIZE);
		assert.equal(initialized.result.instructions, "real");
		assert.deepEqual(announced(initialized), [true, true]);
		assert.deepEqual((await second.ask("tools/list")).result.tools, [TOOL]);
		assert.deepEqual((await second.ask("prompts/list")).result.prompts, [PROMPT]);
		const call = await second.ask("tools/call", { name: TOOL.name, arguments: {} });
		assert.equal(call.result.isError, true);
		assert.match(call.result.content[0].text, /closed/);
		assert.match(call.result.content[0].text, /start it/);
	} finally {
		await second.stop();
	}
});

test("starts with nothing remembered, and says so when the tools appear", async () => {
	const port = await freePort();
	const folder = settingsFolder(settings(port));
	const run = connect({ POB_SETTINGS_FILE: path.join(folder, "Settings-MCP.xml") });
	let errors = "";
	run.stderr.on("data", (chunk) => errors += chunk);
	let pob;
	try {
		assert.match((await run.ask("initialize", INITIALIZE)).result.instructions, /is closed/);
		assert.deepEqual((await run.ask("tools/list")).result.tools, []);
		// Long enough for a check or two to fail first.
		await new Promise((resolve) => setTimeout(resolve, 2500));
		pob = await fakePob(listingHandler, port);
		await until(() => run.out.some((message) => message.method === "notifications/tools/list_changed"), "the notification");
		assert.deepEqual((await run.ask("tools/list")).result.tools, [TOOL]);
		await run.ask("tools/call", { name: TOOL.name, arguments: {} });
		const call = pob.received.find((request) => request.message.method === "tools/call");
		assert.equal(call.headers["mcp-protocol-version"], "2025-11-25");
		// The two messages that could not be delivered are on stderr, the failed checks are not.
		assert.equal(errors.split("\n").filter((line) => line.includes("127.0.0.1")).length, 2);
	} finally {
		await run.stop();
		pob?.server.close();
	}
});

test("says nothing when Path of Building opens with the lists it gave", async () => {
	const port = await freePort();
	const folder = settingsFolder(settings(port));
	// The same lists, with their keys in another order.
	const temp = settingsFolder(JSON.stringify({
		"prompts/list": { prompts: [{ arguments: [], description: PROMPT.description, name: PROMPT.name }] },
		"tools/list": { tools: [{ inputSchema: TOOL.inputSchema, description: TOOL.description, name: TOOL.name }] },
	}), `path-of-mcp-2-${port}.json`);
	const run = connect({ POB_SETTINGS_FILE: path.join(folder, "Settings-MCP.xml"), ...tempEnv(temp) });
	let pob;
	try {
		await run.ask("initialize", INITIALIZE);
		assert.equal((await run.ask("tools/list")).result.tools.length, 1);
		assert.equal((await run.ask("prompts/list")).result.prompts.length, 1);
		pob = await fakePob(listingHandler, port);
		const asked = (method) => pob.received.some((request) => request.message.method === method);
		await until(() => asked("tools/list") && asked("prompts/list"), "the check");
		await new Promise((resolve) => setTimeout(resolve, 300));
		assert.deepEqual(run.out.filter((message) => message.method), []);
	} finally {
		await run.stop();
		pob?.server.close();
	}
});

test("starts all the same when the file it remembers in is broken", async () => {
	const port = await freePort();
	const folder = settingsFolder(settings(port));
	const temp = settingsFolder("{not json", `path-of-mcp-2-${port}.json`);
	const run = connect({ POB_SETTINGS_FILE: path.join(folder, "Settings-MCP.xml"), ...tempEnv(temp) });
	try {
		assert.equal((await run.ask("initialize", INITIALIZE)).result.serverInfo.version, "closed");
		assert.deepEqual((await run.ask("tools/list")).result.tools, []);
	} finally {
		await run.stop();
	}
});

test("ends at once on a Node.js without fetch, and says which one it needs", async () => {
	const child = spawn(process.execPath, ["-e", `delete globalThis.fetch; require(${JSON.stringify(BRIDGE)})`], { env: tempEnv(), stdio: ["pipe", "ignore", "pipe"] });
	let err = "";
	child.stderr.on("data", (chunk) => err += chunk);
	let code;
	child.on("close", (status) => code = status);
	try {
		await until(() => code !== undefined, "it to end");
	} finally {
		child.kill();
	}
	assert.equal(code, 1);
	assert.match(err, /needs Node\.js 18 or later/);
});

test("reads the settings of the program folder it is in", async () => {
	const pob = await fakePob(standardHandler);
	const program = settingsFolder(settings(pob.port), "Settings.xml");
	fs.writeFileSync(path.join(program, "Launch.lua"), "");
	fs.mkdirSync(path.join(program, "Modules"));
	const copy = path.join(program, "Modules", "McpConnector.js");
	fs.copyFileSync(BRIDGE, copy);
	// If the rule fails, the search for the installed copy's settings must not reach this computer's: no reg.exe on the
	// path, and an empty home.
	const home = settingsFolder();
	const run = connect({ POB_SETTINGS_FILE: "", PATH: home, USERPROFILE: home, HOME: home }, copy);
	try {
		assert.equal((await run.ask("tools/list")).result?.echo, "tools/list");
	} finally {
		await run.stop();
		pob.server.close();
	}

	process.env.POB_MCP_BRIDGE_TEST = "1";
	const { portableSettings } = require(BRIDGE);
	const folder = settingsFolder("", "Launch.lua");
	assert.equal(portableSettings(folder), path.join(folder, "Settings.xml"));
	fs.writeFileSync(path.join(folder, "installed.cfg"), "");
	assert.equal(portableSettings(folder), undefined);
	assert.equal(portableSettings(settingsFolder()), undefined);
});

test("never remembers a 2026-07-28 answer", async () => {
	const pob = await fakePob(listingHandler);
	const folder = settingsFolder(settings(pob.port));
	const run = connect({ POB_SETTINGS_FILE: path.join(folder, "Settings-MCP.xml") });
	try {
		assert.deepEqual((await run.ask("tools/list", { _meta: MODERN_META })).result.tools, [TOOL]);
		await closePob(pob);
		assert.deepEqual((await run.ask("tools/list")).result.tools, []);
		assert.match((await run.ask("tools/list", { _meta: MODERN_META })).error.message, /is closed/);
	} finally {
		await run.stop();
	}
});
