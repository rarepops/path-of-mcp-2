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
		// Sends a request without waiting: gives a function that is its reply once it is there.
		send(method, params) {
			const request = { jsonrpc: "2.0", id: ++id, method, params };
			child.stdin.write(JSON.stringify(request) + "\n");
			return () => out.find((message) => message.id === request.id);
		},
		async ask(method, params) {
			const reply = this.send(method, params);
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
	// If the rule fails, the search for the installed copy's settings must not reach this computer's: reg.exe is not run
	// (startless), and the home is empty.
	const home = settingsFolder();
	const run = connect({ POB_SETTINGS_FILE: "", USERPROFILE: home, HOME: home }, startless({ bridge: copy }).script);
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

// app_start. No test here can start a program: the connector runs with spawn replaced.

// The program's exe in an installed or portable copy, and in a copy of the repository (its braces are part of the name).
const INSTALLED_EXE = "Path of Building-PoE2.exe";
const CHECKOUT_EXE = "Path{space}of{space}Building-PoE2.exe";
const APP_START_CALL = { name: "app_start", arguments: {} };
const namesOf = (reply) => reply.result.tools.map((tool) => tool.name);
const textOf = (reply) => reply.result.content[0].text;
const pause = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

// A program folder whose name has a space, an & and an é, with an empty file under a name of the program's.
function programFolder(exe = INSTALLED_EXE) {
	const folder = path.join(newFolder(), "Tom & Jerry é");
	fs.mkdirSync(folder);
	if (exe) {
		fs.writeFileSync(path.join(folder, exe), "");
	}
	return folder;
}

// Settings that also say where the program is, as the program saves them.
function settingsWithFolder(port, folder) {
	return settings(port, ` folder="${folder.replace(/&/g, "&amp;")}"`);
}

function fileEnv(content) {
	return { POB_SETTINGS_FILE: path.join(settingsFolder(content), "Settings-MCP.xml") };
}

// The connector as a client runs it, with app_start's times shortened, and spawn and reg.exe replaced: each start is
// written to a file instead of happening, and reg.exe is not run (registry is what it prints then). It is on Windows
// unless platform says otherwise, whatever computer the tests are on; fail is for a start that fails.
function startless({ times = {}, fail, platform = "win32", registry, bridge = BRIDGE } = {}) {
	const folder = newFolder();
	const script = path.join(folder, "connector.js");
	const log = path.join(folder, "starts.jsonl");
	const registryLog = path.join(folder, "registry.txt");
	fs.writeFileSync(script, `
		const fs = require("fs");
		const childProcess = require("child_process");
		const { EventEmitter } = require("events");
		childProcess.execFileSync = (file) => {
			fs.appendFileSync(${JSON.stringify(registryLog)}, file + "\\n");
			${registry ? `return ${JSON.stringify(registry)};` : `throw new Error("a test must not read the registry");`}
		};
		childProcess.spawn = (command, args, options) => {
			const child = new EventEmitter();
			let unref = false;
			child.unref = () => unref = true;
			process.nextTick(() => {
				fs.appendFileSync(${JSON.stringify(log)}, JSON.stringify({ command, args, options, unref }) + "\\n");
				${fail ? `child.emit("error", new Error(${JSON.stringify(fail)}));` : `child.emit("spawn");`}
			});
			return child;
		};
		Object.defineProperty(process, "platform", { value: ${JSON.stringify(platform)} });
		process.env.POB_MCP_BRIDGE_TEST = "1";
		const connector = require(${JSON.stringify(bridge)});
		Object.assign(connector.appStartTimes, ${JSON.stringify(times)});
		connector.main();
	`);
	const lines = (file) => fs.existsSync(file) ? fs.readFileSync(file, "utf8").trim().split("\n") : [];
	return { script, starts: () => lines(log).map((line) => JSON.parse(line)), asked: () => lines(registryLog) };
}

// A program of Windows' own, as the connector names it: by its full path.
const windowsProgram = (...parts) => path.join(process.env.SystemRoot || "C:\\Windows", ...parts);

// What starting the program in a folder hands to spawn: the path quoted here, as explorer.exe splits it otherwise.
function started(folder, exe = INSTALLED_EXE) {
	return {
		command: windowsProgram("explorer.exe"),
		args: [`"${path.join(folder, exe)}"`],
		options: { detached: true, stdio: "ignore", windowsVerbatimArguments: true },
		unref: true,
	};
}

test("offers app_start last in the tool list, open or closed, when the program's folder holds it", async () => {
	for (const exe of [INSTALLED_EXE, CHECKOUT_EXE]) {
		let pob = await fakePob(listingHandler);
		const { port } = pob;
		const temp = tempEnv();
		const run = connect({ ...fileEnv(settingsWithFolder(port, programFolder(exe))), ...temp }, startless().script);
		try {
			await run.ask("initialize", INITIALIZE);
			const open = await run.ask("tools/list");
			assert.deepEqual(namesOf(open), [TOOL.name, "app_start"]);
			const appStart = open.result.tools.at(-1);
			assert.equal(appStart.title, "Start Path of Building");
			assert.match(appStart.description, /[Ss]tart.*closed.*open/);
			assert.deepEqual(appStart.inputSchema, { type: "object", properties: {}, additionalProperties: false });
			assert.deepEqual(appStart.annotations, { readOnlyHint: false, destructiveHint: false, idempotentHint: true, openWorldHint: false });
			// The program's list is what is remembered.
			const kept = JSON.parse(fs.readFileSync(path.join(temp.TEMP, `path-of-mcp-2-${port}.json`), "utf8"));
			assert.deepEqual(kept["tools/list"].tools, [TOOL]);
			await closePob(pob);
			assert.deepEqual(namesOf(await run.ask("tools/list")), [TOOL.name, "app_start"]);
		} finally {
			await run.stop();
			pob.server.close();
		}
	}
});

test("leaves 2026-07-28 messages to the program, and counts no change of the list for app_start", async () => {
	let pob = await fakePob(listingHandler);
	const { port } = pob;
	const run = connect(fileEnv(settingsWithFolder(port, programFolder())), startless().script);
	// The check the connector makes of a program that has opened again: it says nothing when the lists are unchanged.
	const reopen = async () => {
		pob = await fakePob(listingHandler, port);
		const asked = (method) => pob.received.some((request) => request.message.method === method);
		await until(() => asked("tools/list") && asked("prompts/list"), "the check");
		await pause(300);
		assert.deepEqual(run.out.filter((message) => message.method), []);
	};
	try {
		await run.ask("initialize", INITIALIZE);
		assert.deepEqual(namesOf(await run.ask("tools/list")), [TOOL.name, "app_start"]);
		assert.deepEqual(namesOf(await run.ask("tools/list", { _meta: MODERN_META })), [TOOL.name]);
		await run.ask("tools/call", { ...APP_START_CALL, _meta: MODERN_META });
		assert.ok(pob.received.some((request) => request.message.method === "tools/call"), "a 2026-07-28 call goes on");
		await closePob(pob);
		// The list the client has is the one the open program gave.
		await run.ask("tools/call", { name: TOOL.name, arguments: {} });
		await reopen();
		// And then the one remembered.
		await closePob(pob);
		assert.deepEqual(namesOf(await run.ask("tools/list")), [TOOL.name, "app_start"]);
		await reopen();
	} finally {
		await run.stop();
		pob.server.close();
	}
});

test("does not offer app_start without the program's folder or exe, off Windows, or with a token or port given", async () => {
	const pob = await fakePob(listingHandler);
	const offered = async (content, options, act, env) => {
		const run = connect({ ...fileEnv(content), ...env }, startless(options).script);
		try {
			return act ? await act(run) : namesOf(await run.ask("tools/list"));
		} finally {
			await run.stop();
		}
	};
	try {
		assert.deepEqual(await offered(settingsWithFolder(pob.port, programFolder())), [TOOL.name, "app_start"]);
		assert.deepEqual(await offered(settings(pob.port)), [TOOL.name]);
		assert.deepEqual(await offered(settingsWithFolder(pob.port, programFolder("Path of Building.exe"))), [TOOL.name]);
		assert.deepEqual(await offered(settingsWithFolder(pob.port, programFolder()), { platform: "linux" }), [TOOL.name]);
		// A token or port given by hand: the settings file found may be another copy's, and its exe the wrong one.
		for (const given of [{ POB_MCP_TOKEN: "secret" }, { POB_MCP_PORT: String(pob.port) }]) {
			assert.deepEqual(await offered(settingsWithFolder(pob.port, programFolder()), {}, undefined, given), [TOOL.name]);
		}
		// The exe goes while the connector runs, then the program closes: the list from memory has no app_start either.
		const folder = programFolder();
		await offered(settingsWithFolder(pob.port, folder), {}, async (run) => {
			assert.deepEqual(namesOf(await run.ask("tools/list")), [TOOL.name, "app_start"]);
			fs.rmSync(path.join(folder, INSTALLED_EXE));
			assert.deepEqual(namesOf(await run.ask("tools/list")), [TOOL.name]);
			await closePob(pob);
			assert.deepEqual(namesOf(await run.ask("tools/list")), [TOOL.name]);
			// Called all the same, it says what helps.
			const reply = await run.ask("tools/call", APP_START_CALL);
			assert.equal(reply.result.isError, true);
			assert.match(textOf(reply), /is closed\. Ask the user to start it/);
		});
	} finally {
		pob.server.close();
	}
});

test("app_start starts the closed program once for two calls, and again once it has answered and closed", async () => {
	const port = await freePort();
	const folder = programFolder();
	// The client is told of no change here, so there is no list to wait for.
	const { script, starts } = startless({ times: { lookMs: 20, listMs: 60000 } });
	const run = connect(fileEnv(settingsWithFolder(port, folder)), script);
	let pob;
	try {
		const first = run.send("tools/call", APP_START_CALL);
		const second = run.send("tools/call", APP_START_CALL);
		await until(() => starts().length, "the start");
		await pause(500);
		assert.equal(first(), undefined, "it waits for the server");
		assert.equal(second(), undefined);
		pob = await fakePob(listingHandler, port);
		for (const reply of [first, second]) {
			await until(reply, "the answer of app_start");
			assert.ok(!reply().result.isError, textOf(reply()));
			assert.match(textOf(reply()), /is open.*app_status/);
		}
		assert.deepEqual(starts(), [started(folder)]);
		assert.ok(pob.received.every((request) => request.message.method !== "tools/call"), "the program never sees the call");
		// The program answered, so it was started: closed again within the minute, it is started again at once.
		await closePob(pob);
		const third = run.send("tools/call", APP_START_CALL);
		await until(() => starts().length === 2, "a second start");
		pob = await fakePob(listingHandler, port);
		await until(third, "the answer of app_start");
		assert.match(textOf(third()), /app_status/);
		assert.deepEqual(starts(), [started(folder), started(folder)]);
		assert.ok(pob.received.every((request) => request.message.method !== "tools/call"), "the program never sees the call");
	} finally {
		await run.stop();
		pob?.server.close();
	}
});

test("app_start waits a minute to start again a program that has not answered, not one that has", async () => {
	const port = await freePort();
	const folder = programFolder(CHECKOUT_EXE);
	const { script, starts } = startless({ times: { lookMs: 20, waitMs: 100, againMs: 2000 } });
	const run = connect(fileEnv(settingsWithFolder(port, folder)), script);
	let pob;
	// A call of app_start while nothing answers: how many starts there have been once it gave up.
	const call = async () => {
		assert.match(textOf(await run.ask("tools/call", APP_START_CALL)), /has not answered/);
		return starts().length;
	};
	try {
		assert.equal(await call(), 1);
		assert.equal(await call(), 1, "not again within the time");
		await pause(2000);
		assert.equal(await call(), 2, "again after it");
		// The program opens and answers another message, so it was started: closed again, app_start starts it at once.
		pob = await fakePob(listingHandler, port);
		await run.ask("tools/call", { name: TOOL.name, arguments: {} });
		await closePob(pob);
		assert.equal(await call(), 3, "at once");
		assert.deepEqual(starts(), Array(3).fill(started(folder, CHECKOUT_EXE)));
	} finally {
		await run.stop();
		pob?.server.close();
	}
});

test("app_start starts nothing while the program is open, busy or answering wrongly", async () => {
	const cases = [
		["open", listingHandler, /is already open/, false],
		// The first look has no time limit: a long calculation answers late.
		["busy", (req, res, message) => setTimeout(() => listingHandler(req, res, message), 600), /is already open/, false],
		["refused token", (req, res) => json(res, { jsonrpc: "2.0", id: null, error: { code: -32600, message: "no" } }, 401), /refused the token/, true],
		["hangs up", (req, res) => res.socket.destroy(), /did not answer/, true],
	];
	for (const [name, handler, expected, isError] of cases) {
		const pob = await fakePob(handler);
		const { script, starts } = startless({ times: { lookMs: 20, waitMs: 100 } });
		const run = connect(fileEnv(settingsWithFolder(pob.port, programFolder())), script);
		try {
			const reply = await run.ask("tools/call", APP_START_CALL);
			assert.match(textOf(reply), expected, name);
			assert.equal(Boolean(reply.result.isError), isError, name);
			assert.deepEqual(starts(), [], name);
			assert.deepEqual(pob.received.map((request) => request.message.method), ["ping"], name);
		} finally {
			await run.stop();
			await closePob(pob);
		}
	}
});

test("app_start gives up when the server never answers, and says when the program could not be started", async () => {
	const port = await freePort();
	const env = fileEnv(settingsWithFolder(port, programFolder()));
	const times = { lookMs: 20, waitMs: 700 };
	let pob;
	const withConnector = async (options, act) => {
		const harness = startless(options);
		const run = connect(env, harness.script);
		try {
			await act(run, harness.starts);
		} finally {
			await run.stop();
		}
	};
	// The client listed the tools while the program was open: after app_start gave up, it is still told when the program
	// opens later, changed by an update, say.
	await withConnector({ times }, async (run, starts) => {
		pob = await fakePob(listingHandler, port);
		try {
			await run.ask("tools/list");
			await closePob(pob);
			const began = Date.now();
			const reply = await run.ask("tools/call", APP_START_CALL);
			assert.ok(Date.now() - began >= 700, "it waits for the time limit");
			assert.equal(reply.result.isError, true);
			assert.match(textOf(reply), /was started, but its MCP server has not answered.*look at its window/);
			assert.equal(starts().length, 1);
			pob = await fakePob((req, res, message) => message.method === "tools/list"
				? json(res, { jsonrpc: "2.0", id: message.id, result: { tools: [TOOL, { ...TOOL, name: "tree_plan" }] } })
				: listingHandler(req, res, message), port);
			await until(() => run.out.some((message) => message.method === "notifications/tools/list_changed"), "the notification");
		} finally {
			await closePob(pob);
		}
	});
	// A program that opened but answers nothing: the look still waiting when the time is up is given up. Long enough for
	// the program to be there before that, on a busy computer too.
	await withConnector({ times: { ...times, waitMs: 2000 } }, async (run, starts) => {
		const reply = run.send("tools/call", APP_START_CALL);
		await until(() => starts().length, "the start");
		pob = await fakePob(() => { }, port);
		try {
			await until(reply, "the answer of app_start");
			assert.match(textOf(reply()), /has not answered/);
			assert.ok(pob.received.length, "it looked");
		} finally {
			await closePob(pob);
		}
	});
	await withConnector({ times, fail: "spawn explorer.exe ENOENT" }, async (run, starts) => {
		for (const count of [1, 2]) {
			const reply = await run.ask("tools/call", APP_START_CALL);
			assert.equal(reply.result.isError, true);
			assert.match(textOf(reply), /could not be started: spawn explorer\.exe ENOENT/);
			assert.equal(starts().length, count, "a later call tries again");
		}
	});
});

test("app_start says why starting would not help when the server is off or has no token", async () => {
	const pob = await fakePob(listingHandler);
	const content = settingsWithFolder(pob.port, programFolder());
	try {
		for (const [broken, expected] of [
			[content.replace('enabled="true"', 'enabled="false"'), /turned off/],
			[content.replace('token="secret"', 'token=""'), /No MCP server token found/],
		]) {
			const { script, starts } = startless();
			const run = connect(fileEnv(broken), script);
			try {
				assert.deepEqual(namesOf(await run.ask("tools/list")), ["app_start"]);
				const reply = await run.ask("tools/call", APP_START_CALL);
				assert.equal(reply.result.isError, true);
				assert.match(textOf(reply), expected);
				assert.deepEqual(starts(), []);
			} finally {
				await run.stop();
			}
		}
		assert.deepEqual(pob.received, [], "nothing is sent");
	} finally {
		pob.server.close();
	}
});

test("names app_start, then the user, in the words for a closed program when it is there", async () => {
	const port = await freePort();
	const words = async (content) => {
		const run = connect(fileEnv(content), startless().script);
		try {
			const initialized = await run.ask("initialize", INITIALIZE);
			const called = await run.ask("tools/call", { name: TOOL.name, arguments: {} });
			const prompted = await run.ask("prompts/get", { name: PROMPT.name });
			return [initialized.result.instructions, textOf(called), prompted.error.message];
		} finally {
			await run.stop();
		}
	};
	for (const each of await words(settingsWithFolder(port, programFolder()))) {
		assert.match(each, /app_start.*ask the user/);
	}
	for (const each of await words(settings(port))) {
		assert.doesNotMatch(each, /app_start/);
		assert.match(each, /Ask the user to start it/);
	}
});

test("goes on answering while app_start waits, and leaves when the client does", async () => {
	const port = await freePort();
	const { script, starts } = startless();
	const run = connect(fileEnv(settingsWithFolder(port, programFolder())), script);
	try {
		const reply = run.send("tools/call", APP_START_CALL);
		await until(() => starts().length, "the start");
		const began = Date.now();
		await run.ask("ping");
		assert.ok(Date.now() - began < 1000, "a ping is answered at once");
		assert.deepEqual(namesOf(await run.ask("tools/list")), ["app_start"]);
		assert.equal(reply(), undefined, "app_start is still waiting");
	} finally {
		// The wait, a minute long, does not keep the connector running.
		await run.stop();
	}
});

test("app_start has the client told of the tools before it answers, and only once", async () => {
	const port = await freePort();
	const { script, starts } = startless({ times: { lookMs: 20, listMs: 300 } });
	const run = connect(fileEnv(settingsWithFolder(port, programFolder())), script);
	const told = () => run.out.filter((message) => message.method === "notifications/tools/list_changed");
	let pob;
	try {
		await run.ask("initialize", INITIALIZE);
		assert.deepEqual(namesOf(await run.ask("tools/list")), ["app_start"]);
		const reply = run.send("tools/call", APP_START_CALL);
		await until(() => starts().length, "the start");
		pob = await fakePob(listingHandler, port);
		await until(reply, "the answer of app_start");
		assert.equal(told().length, 1);
		assert.ok(run.out.indexOf(told()[0]) < run.out.indexOf(reply()), "told before the answer");
		// Longer than the connector's looks while the program is away take: they do not tell it again.
		await pause(2500);
		assert.equal(told().length, 1);
	} finally {
		await run.stop();
		pob?.server.close();
	}
});

test("app_start answers once the client has the tools it was told of", async () => {
	const port = await freePort();
	const { script, starts } = startless({ times: { lookMs: 20 } });
	const run = connect(fileEnv(settingsWithFolder(port, programFolder())), script);
	let pob;
	try {
		await run.ask("initialize", INITIALIZE);
		assert.deepEqual(namesOf(await run.ask("tools/list")), ["app_start"]);
		const reply = run.send("tools/call", APP_START_CALL);
		await until(() => starts().length, "the start");
		// Just opened, it is slow; the client asks for the list as soon as it is told.
		pob = await fakePob((req, res, message) => setTimeout(() => listingHandler(req, res, message), 200), port);
		await until(() => run.out.some((message) => message.method === "notifications/tools/list_changed"), "the notification");
		const list = run.send("tools/list");
		await until(reply, "the answer of app_start");
		assert.ok(list(), "the list goes first");
		assert.deepEqual(namesOf(list()), [TOOL.name, "app_start"]);
		assert.ok(run.out.indexOf(list()) < run.out.indexOf(reply()));
	} finally {
		await run.stop();
		pob?.server.close();
	}
});

test("asks reg.exe where Documents is by its full path", async () => {
	const pob = await fakePob(standardHandler);
	const documents = settingsFolder(settings(pob.port));
	const { script, asked } = startless({ registry: `\r\n    Personal    REG_EXPAND_SZ    ${documents}\r\n` });
	const run = connect({ POB_SETTINGS_FILE: "${DOCUMENTS}/Settings-MCP.xml" }, script);
	try {
		assert.equal((await run.ask("tools/list")).result.echo, "tools/list");
		assert.deepEqual(asked(), [windowsProgram("System32", "reg.exe")]);
	} finally {
		await run.stop();
		pob.server.close();
	}
});

test("tells the client of app_start, before the answer that names it, when its list is older than the folder", async () => {
	const pob = await fakePob(listingHandler);
	const file = path.join(settingsFolder(settings(pob.port)), "Settings-MCP.xml");
	const run = connect({ POB_SETTINGS_FILE: file }, startless().script);
	const told = () => run.out.filter((message) => message.method === "notifications/tools/list_changed");
	const call = (meta) => run.ask("tools/call", { name: TOOL.name, arguments: {}, _meta: meta });
	try {
		await run.ask("initialize", INITIALIZE);
		assert.deepEqual(namesOf(await run.ask("tools/list")), [TOOL.name]);
		// The program says where it is when it saves its settings, as it does on closing.
		fs.writeFileSync(file, settingsWithFolder(pob.port, programFolder()));
		await closePob(pob);
		await call(MODERN_META);
		assert.equal(told().length, 0, "a 2026-07-28 request is only passed on");
		const closed = await call();
		assert.match(textOf(closed), /app_start/);
		assert.equal(told().length, 1);
		assert.ok(run.out.indexOf(told()[0]) < run.out.indexOf(closed), "told before the answer");
		await call();
		assert.equal(told().length, 1, "told once, though it has not asked for the list");
		assert.deepEqual(namesOf(await run.ask("tools/list")), [TOOL.name, "app_start"]);
		await call();
		assert.equal(told().length, 1);
	} finally {
		await run.stop();
		pob.server.close();
	}
});
