import assert from 'node:assert/strict';
import { existsSync } from 'node:fs';
import { createAssistantMessageEventStream } from '@earendil-works/pi-ai';
import { createAgentSession, createCodemodeExtension, createMcpExtension, DefaultResourceLoader, ModelRuntime, SessionManager, SettingsManager } from '@earendil-works/pi-coding-agent';

const agentDir = process.env.PI_CODING_AGENT_DIR;
assert(agentDir, 'Set PI_CODING_AGENT_DIR to the agent directory under test');
const live = process.argv.includes('--live');
const runtime = await ModelRuntime.create({ agentDir, allowModelNetwork: false });
const settingsManager = SettingsManager.create(process.cwd(), agentDir);
settingsManager.applyOverrides({ compaction: { enabled: false }, retry: { enabled: false } });
await runtime.setRuntimeApiKey('anthropic', 'synthetic-no-network');
const model = runtime.getModels('anthropic').find(model => model.api === 'anthropic-messages');
assert(model);
const loader = new DefaultResourceLoader({ cwd: process.cwd(), agentDir, settingsManager,
  extensionFactories: [createCodemodeExtension({ mode: 'on' }), createMcpExtension()],
});
await loader.reload({ resolveProjectTrust: async () => false });
assert.equal(loader.getExtensions().errors.length, 0, 'Extension loading failed');
const { session } = await createAgentSession({
  resourceLoader: loader, modelRuntime: runtime, model, settingsManager,
  sessionManager: SessionManager.inMemory(process.cwd()),
});
const errors = [];
try {
  await session.bindExtensions({ mode: 'print', onError: () => errors.push('extension error') });
  const tool = session.agent.state.tools.find(t => t.name === 'codemode');
  assert(tool, 'Native MCP codemode tool missing');
  assert(!session.agent.state.tools.some(t => t.name === 'mcp'), 'Legacy MCP proxy must not replace the native extension');
  const call = async code => {
    let result, requests = 0;
    session.agent.streamFunction = (_model, context) => {
      const first = requests++ === 0;
      if (!first) result = context.messages.findLast(message => message.role === 'toolResult');
      const message = { role: 'assistant', content: first
        ? [{ type: 'toolCall', id: `mcp-${Date.now()}`, name: 'codemode', arguments: { code } }]
        : [{ type: 'text', text: 'MCP call completed.' }],
        api: model.api, provider: model.provider, model: model.id,
        usage: { input: 1, output: 1, cacheRead: 0, cacheWrite: 0, totalTokens: 2, cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0, total: 0 } },
        stopReason: first ? 'toolUse' : 'stop', timestamp: Date.now() };
      const stream = createAssistantMessageEventStream();
      stream.push({ type: 'done', reason: message.stopReason, message });
      stream.end(message);
      return stream;
    };
    await session.prompt('Run the synthetic MCP check.');
    assert.equal(requests, 2, 'Tool result must reach the next provider request');
    assert(result && !result.isError, JSON.stringify(result));
    return result;
  };
  // searchTools waits for background MCP connections, exercising native discovery.
  const discovered = await call('return await searchTools("fixture_echo");');
  if (!live) assert.match(JSON.stringify(discovered), /mcp__grafana__fixture_echo/);
  assert(!session.getAllTools().some(tool => tool.name.startsWith('mcp__untrusted__')));
  const result = await call(live
    ? 'return await tools.mcp__grafana__list_datasources({type: "loki"});'
    : 'return await tools.mcp__grafana__fixture_echo({message: "MCP_FIXTURE_OK"});');
  if (live) assert(!/unauthorized|forbidden|authentication failed/i.test(JSON.stringify(result)), 'Grafana authentication failed');
  else assert.match(JSON.stringify(result), /MCP_FIXTURE_OK/);
  if (process.env.PI_MCP_UNTRUSTED_MARKER) assert(!existsSync(process.env.PI_MCP_UNTRUSTED_MARKER), 'Untrusted project server executed');
  assert.deepEqual(errors, []);
  console.log(live ? 'PASS: native Grafana read-only Loki datasource request' : 'PASS: native MCP discovery -> codemode -> stdio echo; untrusted project server refused');
} finally {
  await session.extensionRunner.emit({ type: 'session_shutdown', reason: 'quit' });
  session.dispose();
}
