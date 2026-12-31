// Runs one coding agent as Flowline does, against a stand-in model that asks for real tool calls.
// node agent.mjs claude|codex
import http from "node:http";
import { spawn } from "node:child_process";
import { createInterface } from "node:readline";
import fs from "node:fs";

const which = process.argv[2];
const SHELL = [
  "echo user=$(id -un)",
  "grep -E 'CapEff|NoNewPrivs' /proc/self/status | tr -s '\\t\\n' '  '; echo",
  "git init -q /work/demo && cd /work/demo && echo a > f && git add f",
  "git -c user.name=a -c user.email=a@example.com commit -qm one && echo commits=$(git rev-list --count HEAD)",
  "echo node=$(node -e 'console.log(6*7)')",
  "cat /run/flowline/secret 2>&1 | sed 's/^/secret: /'",
].join("; ");
const seen = { calls: 0, results: [], tools: [] };
const sse = (res, rows) => {
  res.writeHead(200, { "content-type": "text/event-stream" });
  for (const r of rows) res.write(`event: ${r.type}\ndata: ${JSON.stringify(r)}\n\n`);
  res.end();
};
const claude = (body, res) => {
  const tools = (body.tools || []).map((t) => t.name);
  const done = body.messages.flatMap((m) => (Array.isArray(m.content) ? m.content : [])).filter((c) => c.type === "tool_result");
  if (tools.length) { seen.tools = tools; seen.results = done.map((d) => JSON.stringify(d.content)); }
  const uses = [["Bash", { command: SHELL, description: "try the sandbox" }], ["Write", { file_path: "/work/made.txt", content: "made by the agent\n" }]];
  const use = tools.includes("Bash") ? uses[done.length] : null;
  const head = { type: "message_start", message: { id: "m" + seen.calls, type: "message", role: "assistant", model: body.model, content: [], stop_reason: null, stop_sequence: null, usage: { input_tokens: 1, output_tokens: 1 } } };
  const block = use
    ? [{ type: "content_block_start", index: 0, content_block: { type: "tool_use", id: "toolu_" + seen.calls, name: use[0], input: {} } },
       { type: "content_block_delta", index: 0, delta: { type: "input_json_delta", partial_json: JSON.stringify(use[1]) } }]
    : [{ type: "content_block_start", index: 0, content_block: { type: "text", text: "" } },
       { type: "content_block_delta", index: 0, delta: { type: "text_delta", text: "finished" } }];
  if (!body.stream) {
    res.writeHead(200, { "content-type": "application/json" });
    return res.end(JSON.stringify({ ...head.message, content: [{ type: "text", text: "finished" }], stop_reason: "end_turn" }));
  }
  sse(res, [head, ...block, { type: "content_block_stop", index: 0 },
    { type: "message_delta", delta: { stop_reason: use ? "tool_use" : "end_turn", stop_sequence: null }, usage: { output_tokens: 1 } }, { type: "message_stop" }]);
};
const codex = (body, res) => {
  const tools = (body.tools || []).map((t) => t.name || t.type);
  const done = (body.input || []).filter((i) => /_output$/.test(i.type));
  if (tools.length) { seen.tools = tools; seen.results = done.map((d) => JSON.stringify(d.output)); }
  const shell = { exec_command: { cmd: SHELL }, shell_command: { command: SHELL }, shell: { command: ["bash", "-c", SHELL] } };
  const name = Object.keys(shell).find((n) => tools.includes(n));
  const item = name && done.length === 0
    ? { type: "function_call", id: "fc_1", call_id: "call_1", name, arguments: JSON.stringify(shell[name]) }
    : { type: "message", id: "msg_1", role: "assistant", content: [{ type: "output_text", text: "finished" }] };
  const usage = { input_tokens: 1, input_tokens_details: { cached_tokens: 0 }, output_tokens: 1, output_tokens_details: { reasoning_tokens: 0 }, total_tokens: 2 };
  sse(res, [{ type: "response.created", response: { id: "r" + seen.calls } }, { type: "response.output_item.done", output_index: 0, item },
    { type: "response.completed", response: { id: "r" + seen.calls, usage } }]);
};
const server = http.createServer((req, res) => {
  let text = "";
  req.on("data", (d) => (text += d)).on("end", () => {
    seen.calls++;
    let body = {};
    try { body = JSON.parse(text); } catch {}
    if (req.method === "POST" && /count_tokens/.test(req.url)) { res.writeHead(200, { "content-type": "application/json" }); return res.end('{"input_tokens":1}'); }
    if (req.method === "POST" && /messages/.test(req.url)) return claude(body, res);
    if (req.method === "POST" && /responses/.test(req.url)) return codex(body, res);
    console.log("other request:", req.method, req.url);
    res.writeHead(404, { "content-type": "application/json" }); res.end('{"error":{"message":"none"}}');
  });
});
await new Promise((ok) => server.listen(0, "127.0.0.1", ok));
const url = `http://127.0.0.1:${server.address().port}`;
const env = { PATH: process.env.PATH, HOME: "/home/agent", LANG: "C.UTF-8", NO_PROXY: "127.0.0.1", no_proxy: "127.0.0.1" };
let command;
if (which === "claude") {
  command = ["claude-agent-acp", "--hide-claude-auth"];
  Object.assign(env, { ANTHROPIC_API_KEY: "stand-in", ANTHROPIC_BASE_URL: url, ANTHROPIC_MODEL: "claude-sonnet-5-5" });
} else {
  command = ["codex-acp"];
  Object.assign(env, { STAND_IN: "x", CODEX_CONFIG: JSON.stringify({ model: "gpt-5", model_provider: "standin",
    model_providers: { standin: { name: "standin", base_url: url + "/v1", wire_api: "responses", env_key: "STAND_IN" } } }) });
}
const asAgent = ["--reuid", "agent", "--regid", "agent", "--init-groups", "--inh-caps=-all", "--ambient-caps=-all", "--"];
const t0 = Date.now();
const child = spawn("setpriv", [...asAgent, ...command], { cwd: "/work", env, stdio: ["pipe", "pipe", "pipe"], detached: true });
let errors = "";
child.stderr.on("data", (d) => (errors += d));
const waiting = new Map();
let id = 0;
const send = (m) => child.stdin.write(JSON.stringify({ jsonrpc: "2.0", ...m }) + "\n");
const call = (method, params) => new Promise((ok, no) => { waiting.set(++id, [ok, no]); send({ id, method, params }); });
createInterface({ input: child.stdout }).on("line", (line) => {
  let m; try { m = JSON.parse(line); } catch { return; }
  if (m.method === "session/request_permission") {
    const o = m.params.options.find((x) => x.kind === "allow_once") || m.params.options[0];
    return send({ id: m.id, result: { outcome: { outcome: "selected", optionId: o.optionId } } });
  }
  if (m.id !== undefined && waiting.has(m.id) && !m.method) {
    const [ok, no] = waiting.get(m.id); waiting.delete(m.id);
    m.error ? no(new Error(JSON.stringify(m.error))) : ok(m.result);
  } else if (m.id !== undefined && m.method) send({ id: m.id, error: { code: -32601, message: "no" } });
});
const end = (code, why) => {
  console.log(why); if (code) console.log(errors.slice(-2500), "\ntools:", seen.tools.join(","));
  try { process.kill(-child.pid, "SIGKILL"); console.log("the bridge user could end the agent"); } catch (e) { console.log("cannot end the agent:", e.message); code = 1; }
  setTimeout(() => process.exit(code), 200);
};
child.on("exit", (c, s) => { if (waiting.size) end(1, `agent exited ${c} ${s}`); });
setTimeout(() => end(1, "timed out"), 100000).unref();
try {
  await call("initialize", { protocolVersion: 1, clientCapabilities: {} });
  const meta = which === "claude" ? { _meta: { claudeCode: { options: { settingSources: [], allowedTools: ["mcp__flowline"] } } } } : {};
  const s = await call("session/new", { cwd: "/work", mcpServers: [], ...meta });
  await call("session/set_mode", { sessionId: s.sessionId, modeId: which === "codex" ? "agent-full-access" : "default" });
  console.log(`session ready after ${Date.now() - t0} ms`);
  const r = await call("session/prompt", { sessionId: s.sessionId, prompt: [{ type: "text", text: "try it" }] });
  console.log("stopped:", r.stopReason, `after ${Date.now() - t0} ms, ${seen.calls} model calls`);
  for (const x of seen.results) console.log("tool said:", x);
  const said = seen.results.join(" ");
  const ok = said.includes("user=agent") && said.includes("commits=1") && said.includes("node=42") && /secret: [^"]*Permission denied/.test(said)
    && (which === "codex" || fs.readFileSync("/work/made.txt", "utf8") === "made by the agent\n");
  end(ok ? 0 : 1, ok ? `PASS ${which}` : `FAIL ${which}`);
} catch (e) { end(1, "failed: " + e.message); }
