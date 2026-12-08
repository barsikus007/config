import { readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';

const [, , srcDir] = process.argv;
if (!srcDir) {
  throw new Error('Usage: patch.mjs <dist/src>');
}

function replaceExact(source, label, target, replacement) {
  const index = source.indexOf(target);
  if (index === -1 || index !== source.lastIndexOf(target)) {
    throw new Error(`ahp-acp-gateway patch: expected single match for ${label}`);
  }
  return source.slice(0, index) + replacement + source.slice(index + target.length);
}

// 1. Patch acp.js to emit chat/activityChanged updates during turns
const acpPath = join(srcDir, 'acp.js');
let acpSource = readFileSync(acpPath, 'utf8');

acpSource = replaceExact(
  acpSource,
  'acp handlePermission activity',
  `        this.callbacks.emit({
            type: "chat/toolCallReady" /* ActionType.ChatToolCallReady */,
            turnId: turn.id,`,
  `        this.callbacks.emit({
            type: "chat/activityChanged" /* ActionType.ChatActivityChanged */,
            turnId: turn.id,
            activity: 'Waiting for approval',
        });
        this.callbacks.emit({
            type: "chat/toolCallReady" /* ActionType.ChatToolCallReady */,
            turnId: turn.id,`,
);

acpSource = replaceExact(
  acpSource,
  'acp agent_message_chunk activity',
  `            case 'agent_message_chunk': {
                if (update.content.type !== 'text')
                    return;
                turn.reasoningPart = undefined;`,
  `            case 'agent_message_chunk': {
                if (update.content.type !== 'text')
                    return;
                this.emitActivity(turn.id, 'Responding...');
                turn.reasoningPart = undefined;`,
);

acpSource = replaceExact(
  acpSource,
  'acp agent_thought_chunk activity',
  `            case 'agent_thought_chunk': {
                if (update.content.type !== 'text')
                    return;
                turn.markdownPart = undefined;`,
  `            case 'agent_thought_chunk': {
                if (update.content.type !== 'text')
                    return;
                this.emitActivity(turn.id, 'Thinking...');
                turn.markdownPart = undefined;`,
);

acpSource = replaceExact(
  acpSource,
  'acp tool_call activity',
  `            case 'tool_call': {
                turn.markdownPart = undefined;
                turn.reasoningPart = undefined;
                this.toolTitles.set(update.toolCallId, update.title);`,
  `            case 'tool_call': {
                turn.markdownPart = undefined;
                turn.reasoningPart = undefined;
                this.toolTitles.set(update.toolCallId, update.title);
                if (update.status !== 'completed' && update.status !== 'failed') {
                    this.emitActivity(turn.id, formatToolActivity(update.title));
                }`,
);

acpSource = replaceExact(
  acpSource,
  'acp tool_call_update activity',
  `                if (update.status === 'in_progress') {
                    this.callbacks.emit({
                        type: "chat/toolCallReady" /* ActionType.ChatToolCallReady */,`,
  `                if (update.status === 'in_progress') {
                    this.emitActivity(turn.id, formatToolActivity(title));
                    this.callbacks.emit({
                        type: "chat/toolCallReady" /* ActionType.ChatToolCallReady */,`,
);

acpSource = replaceExact(
  acpSource,
  'acp appendMarkdown helper -> add emitActivity',
  `    appendMarkdown(turn, content) {`,
  `    emitActivity(turnId, activity) {
        this.callbacks.emit({
            type: "chat/activityChanged" /* ActionType.ChatActivityChanged */,
            turnId,
            activity,
        });
    }
    appendMarkdown(turn, content) {`,
);

acpSource = replaceExact(
  acpSource,
  'acp formatToolActivity helper',
  `function serializeToolInput(rawInput) {`,
  `function formatToolActivity(title) {
    if (typeof title !== 'string')
        return 'Running tool...';
    const trimmed = title.replace(/\\s+/g, ' ').trim();
    if (!trimmed)
        return 'Running tool...';
    return trimmed.length > 80 ? \`\${trimmed.slice(0, 77)}...\` : trimmed;
}
function serializeToolInput(rawInput) {`,
);

writeFileSync(acpPath, acpSource);

// 2. Patch gateway.js for titles, session status/activity sync, and /usage command
const gatewayPath = join(srcDir, 'gateway.js');
let gatewaySource = readFileSync(gatewayPath, 'utf8');

gatewaySource = replaceExact(
  gatewaySource,
  'gateway startup repairSessionMetadata',
  `        this.store.repairInterruptedTurns();
        this.repairChangesetCatalogs();`,
  `        this.store.repairInterruptedTurns();
        this.repairChangesetCatalogs();
        this.repairSessionMetadata();`,
);

gatewaySource = replaceExact(
  gatewaySource,
  'gateway completions merge gateway commands',
  `        const items = (this.commands.get(channel) ?? [])`,
  `        const items = this.getSlashCommands(channel)`,
);

gatewaySource = replaceExact(
  gatewaySource,
  'gateway chat turnCancelled clear activity',
  `            case "chat/turnCancelled" /* ActionType.ChatTurnCancelled */: {
                if (!chat.state.activeTurn || chat.state.activeTurn.id !== action.turnId) {
                    this.broadcastAction(this.store.reject(channel, action, origin, 'Turn is not active'));
                    return;
                }
                const accepted = this.store.apply(channel, action, origin);
                this.broadcastAction(accepted);
                this.syncChatSummary(chat.session, channel);`,
  `            case "chat/turnCancelled" /* ActionType.ChatTurnCancelled */: {
                if (!chat.state.activeTurn || chat.state.activeTurn.id !== action.turnId) {
                    this.broadcastAction(this.store.reject(channel, action, origin, 'Turn is not active'));
                    return;
                }
                const accepted = this.store.apply(channel, action, origin);
                this.broadcastAction(accepted);
                this.clearChatActivity(channel);
                this.syncChatSummary(chat.session, channel);`,
);

gatewaySource = replaceExact(
  gatewaySource,
  'gateway chat session/titleChanged',
  `            case "chat/truncated" /* ActionType.ChatTruncated */: {
                const accepted = this.store.apply(channel, action, origin);
                this.broadcastAction(accepted);
                this.syncChatSummary(chat.session, channel);
                return;
            }
            default: {`,
  `            case "chat/truncated" /* ActionType.ChatTruncated */: {
                const accepted = this.store.apply(channel, action, origin);
                this.broadcastAction(accepted);
                this.syncChatSummary(chat.session, channel);
                return;
            }
            case "session/titleChanged" /* ActionType.SessionTitleChanged */: {
                if (typeof action.title !== 'string') {
                    this.broadcastAction(this.store.reject(channel, action, origin, 'title must be a string'));
                    return;
                }
                this.applyTitleChange(chat.session, channel, action.title, origin);
                return;
            }
            default: {`,
);

gatewaySource = replaceExact(
  gatewaySource,
  'gateway adapter emit deduplicate/clear activity',
  `            emit: (action) => {
                const envelope = this.store.apply(chatResource, action);
                this.broadcastAction(envelope);
                this.syncChatSummary(chat.session, chatResource);`,
  `            emit: (action) => {
                if (action.type === "chat/activityChanged" /* ActionType.ChatActivityChanged */) {
                    const currentChat = this.store.getChat(chatResource);
                    if (currentChat && currentChat.state.activity === action.activity)
                        return;
                }
                const envelope = this.store.apply(chatResource, action);
                this.broadcastAction(envelope);
                if (action.type === "chat/turnComplete" /* ActionType.ChatTurnComplete */
                    || action.type === "chat/turnCancelled" /* ActionType.ChatTurnCancelled */
                    || action.type === "chat/error" /* ActionType.ChatError */) {
                    this.clearChatActivity(chatResource);
                }
                this.syncChatSummary(chat.session, chatResource);`,
);

gatewaySource = replaceExact(
  gatewaySource,
  'gateway adapter sessionTitleChanged',
  `            sessionTitleChanged: (title) => {
                const current = this.store.getSession(chat.session);
                if (!current || current.state.title === title)
                    return;
                const envelope = this.store.apply(chat.session, {
                    type: "session/titleChanged" /* ActionType.SessionTitleChanged */,
                    title,
                });
                this.broadcastAction(envelope);
                this.broadcast('ahp-root://', 'root/sessionSummaryChanged', {
                    channel: 'ahp-root://',
                    session: chat.session,
                    changes: {
                        title,
                        modifiedAt: new Date().toISOString(),
                    },
                });
            },`,
  `            sessionTitleChanged: (title) => {
                this.applyTitleChange(chat.session, chatResource, title);
            },`,
);

gatewaySource = replaceExact(
  gatewaySource,
  'gateway dispatchSessionAction session/titleChanged',
  `            case "session/titleChanged" /* ActionType.SessionTitleChanged */: {
                if (typeof action.title !== 'string') {
                    this.broadcastAction(this.store.reject(sessionResource, action, origin, 'title must be a string'));
                    return;
                }
                const accepted = this.store.apply(sessionResource, action, origin);
                this.broadcastAction(accepted);
                this.broadcast('ahp-root://', 'root/sessionSummaryChanged', {
                    channel: 'ahp-root://',
                    session: sessionResource,
                    changes: {
                        title: action.title,
                        modifiedAt: new Date().toISOString(),
                    },
                });
                return;
            }`,
  `            case "session/titleChanged" /* ActionType.SessionTitleChanged */: {
                if (typeof action.title !== 'string') {
                    this.broadcastAction(this.store.reject(sessionResource, action, origin, 'title must be a string'));
                    return;
                }
                this.applyTitleChange(sessionResource, session.state.defaultChat ?? session.state.chats[0]?.resource, action.title, origin);
                return;
            }`,
);

gatewaySource = replaceExact(
  gatewaySource,
  'gateway runPrompt /usage and initial activity',
  `    async runPrompt(chatResource, adapter, action) {
        try {
            const modelId = action.message?.model?.id;
            if (typeof modelId === 'string' && modelId !== 'default') {
                await adapter.setConfigOption('model', modelId);
            }
            const currentChat = this.store.getChat(chatResource);
            if (!currentChat?.state.activeTurn || currentChat.state.activeTurn.id !== action.turnId)
                return;
            const promptBlocks = await this.buildPromptContentBlocks(action.message);
            const stillActive = this.store.getChat(chatResource);
            if (!stillActive?.state.activeTurn || stillActive.state.activeTurn.id !== action.turnId)
                return;
            await adapter.prompt(action.turnId, promptBlocks);
        }`,
  `    async runPrompt(chatResource, adapter, action) {
        const startedAt = Date.now();
        try {
            if (this.isUsageSlashCommand(chatResource, action.message)) {
                await this.runUsageSlashCommand(chatResource, action.turnId, startedAt);
                return;
            }
            this.setChatActivity(chatResource, 'Thinking...');
            this.syncChatSummary(this.store.getChat(chatResource)?.session, chatResource);
            const modelId = action.message?.model?.id;
            if (typeof modelId === 'string' && modelId !== 'default') {
                await adapter.setConfigOption('model', modelId);
            }
            const currentChat = this.store.getChat(chatResource);
            if (!currentChat?.state.activeTurn || currentChat.state.activeTurn.id !== action.turnId)
                return;
            const promptBlocks = await this.buildPromptContentBlocks(action.message);
            const stillActive = this.store.getChat(chatResource);
            if (!stillActive?.state.activeTurn || stillActive.state.activeTurn.id !== action.turnId)
                return;
            await adapter.prompt(action.turnId, promptBlocks);
        }`,
);

gatewaySource = replaceExact(
  gatewaySource,
  'gateway runPrompt catch clear activity',
  `            this.broadcastAction(envelope);
            this.syncChatSummary(chat.session, chatResource);
        }
    }`,
  `            this.broadcastAction(envelope);
            this.clearChatActivity(chatResource);
            this.syncChatSummary(chat.session, chatResource);
        }
    }`,
);

gatewaySource = replaceExact(
  gatewaySource,
  'gateway syncChatSummary and helpers',
  `    syncChatSummary(sessionResource, chatResource) {
        const chat = this.store.getChat(chatResource);
        if (!chat)
            return;
        const modifiedAt = new Date().toISOString();
        const envelope = this.store.apply(sessionResource, {
            type: "session/chatUpdated" /* ActionType.SessionChatUpdated */,
            chat: chatResource,
            changes: {
                status: chat.state.status,
                activity: chat.state.activity,
                modifiedAt,
            },
        });
        this.broadcastAction(envelope);
        const session = this.store.getSession(sessionResource);
        if (session) {
            const defaultChatSummary = session.state.chats.find((item) => item.resource === (session.state.defaultChat ?? session.state.chats[0]?.resource));
            this.broadcast('ahp-root://', 'root/sessionSummaryChanged', {
                channel: 'ahp-root://',
                session: sessionResource,
                changes: {
                    status: session.state.status,
                    activity: session.state.activity,
                    modifiedAt,
                    ...(defaultChatSummary?.changes === undefined ? {} : { changes: defaultChatSummary.changes }),
                    chats: session.state.chats.map((item) => ({
                        resource: item.resource,
                        title: item.title,
                        status: item.status,
                        modifiedAt: item.modifiedAt,
                        ...(item.changes === undefined ? {} : { changes: item.changes }),
                    })),
                },
            });
        }
    }`,
  `    isAntigravityProvider(providerId) {
        if (providerId === 'antigravity')
            return true;
        const provider = this.config.providers.find((item) => item.id === providerId);
        return Boolean(provider && /(?:^|[\\/])agy$/i.test(provider.command));
    }
    getSlashCommands(chatResource) {
        const base = this.commands.get(chatResource) ?? [];
        const chat = this.store.getChat(chatResource);
        const session = chat ? this.store.getSession(chat.session) : undefined;
        if (!session || !this.isAntigravityProvider(session.provider))
            return base;
        const seen = new Set(base.map((item) => item.name.toLowerCase()));
        const extras = [
            { name: 'usage', description: 'Display model quota usage' },
            { name: 'quota', description: 'Display model quota usage (alias for /usage)' },
        ].filter((item) => !seen.has(item.name));
        return extras.length > 0 ? [...base, ...extras] : base;
    }
    isUsageSlashCommand(chatResource, message) {
        if (!message || typeof message.text !== 'string')
            return false;
        if (Array.isArray(message.attachments) && message.attachments.length > 0)
            return false;
        const chat = this.store.getChat(chatResource);
        const session = chat ? this.store.getSession(chat.session) : undefined;
        if (!session || !this.isAntigravityProvider(session.provider))
            return false;
        return /^\\/(?:usage|quota)(?:\\s+--json)?$/i.test(message.text.trim());
    }
    async runUsageSlashCommand(chatResource, turnId, startedAt) {
        const chat = this.store.getChat(chatResource);
        const session = chat ? this.store.getSession(chat.session) : undefined;
        const provider = session ? this.config.providers.find((item) => item.id === session.provider) : undefined;
        if (!chat || !session || !provider) {
            throw new Error('Unable to resolve Antigravity provider for /usage');
        }
        this.setChatActivity(chatResource, 'Checking quota usage...');
        this.syncChatSummary(session.resource, chatResource);
        const cwd = session.state.workingDirectories?.[0]
            ? resourcePath(session.state.workingDirectories[0])
            : (provider.cwd ? resolvePath(provider.cwd) : process.cwd());
        const env = { ...process.env, ...provider.env };
        let markdown;
        try {
            const { stdout } = await execFileAsync(provider.command, ['usage', '--json'], { cwd, env, timeout: 15_000 });
            const trimmed = stdout.trim();
            try {
                markdown = formatAgyUsageMarkdown(JSON.parse(trimmed));
            }
            catch {
                markdown = trimmed ? \`\\\`\\\`\\\`text\\n\${trimmed}\\n\\\`\\\`\\\`\` : 'No usage data returned by \`agy usage --json\`.';
            }
        }
        catch (jsonError) {
            const jsonDetail = extractExecErrorDetail(jsonError);
            if (/unknown command/i.test(jsonDetail)) {
                markdown = [
                    '\\\`agy usage\\\` is not available in the installed version of \\\`antigravity-cli\\\` (requires \\\`v1.5.22+\\\`).',
                    '',
                    '- Update \\\`antigravity-cli\\\` to \\\`v1.5.22+\\\` so \\\`/usage\\\` and \\\`/quota\\\` can query quotas here.',
                    '- In the meantime, run \\\`/usage\\\` inside the interactive \\\`agy\\\` TUI.',
                ].join('\\n');
            }
            else if (/unknown flag|invalid option/i.test(jsonDetail)) {
                try {
                    const { stdout } = await execFileAsync(provider.command, ['usage'], { cwd, env, timeout: 15_000 });
                    const trimmed = stdout.trim();
                    markdown = trimmed ? \`\\\`\\\`\\\`text\\n\${trimmed}\\n\\\`\\\`\\\`\` : 'No usage data returned by \`agy usage\`.';
                }
                catch (textError) {
                    markdown = \`Failed to run \\\`agy usage\\\`: \${extractExecErrorDetail(textError)}\`;
                }
            }
            else {
                markdown = \`Failed to run \\\`agy usage\\\`: \${jsonDetail}\`;
            }
        }
        const currentChat = this.store.getChat(chatResource);
        if (!currentChat?.state.activeTurn || currentChat.state.activeTurn.id !== turnId)
            return;
        const partId = crypto.randomUUID();
        const partEnvelope = this.store.apply(chatResource, {
            type: "chat/responsePart" /* ActionType.ChatResponsePart */,
            turnId,
            part: { kind: "markdown" /* ResponsePartKind.Markdown */, id: partId, content: '' },
        });
        this.broadcastAction(partEnvelope);
        const deltaEnvelope = this.store.apply(chatResource, {
            type: "chat/delta" /* ActionType.ChatDelta */,
            turnId,
            partId,
            content: markdown,
        });
        this.broadcastAction(deltaEnvelope);
        const completeEnvelope = this.store.apply(chatResource, {
            type: "chat/turnComplete" /* ActionType.ChatTurnComplete */,
            turnId,
            duration: Math.max(0, Date.now() - startedAt),
        });
        this.broadcastAction(completeEnvelope);
        this.clearChatActivity(chatResource);
        this.syncChatSummary(session.resource, chatResource);
    }
    setChatActivity(chatResource, activity) {
        const chat = this.store.getChat(chatResource);
        if (!chat || chat.state.activity === activity)
            return;
        const envelope = this.store.apply(chatResource, {
            type: "chat/activityChanged" /* ActionType.ChatActivityChanged */,
            activity,
        });
        this.broadcastAction(envelope);
    }
    clearChatActivity(chatResource) {
        this.setChatActivity(chatResource, undefined);
    }
    applyTitleChange(sessionResource, chatResource, title, origin) {
        const session = this.store.getSession(sessionResource);
        if (!session)
            return;
        const chat = chatResource ? this.store.getChat(chatResource) : undefined;
        const isDefaultChat = !chatResource
            || chatResource === (session.state.defaultChat ?? session.state.chats[0]?.resource);
        const summaryChat = chatResource
            ? session.state.chats.find((item) => item.resource === chatResource)
            : undefined;
        const sessionNeedsUpdate = isDefaultChat && session.state.title !== title;
        const chatNeedsUpdate = Boolean(chat && chat.state.title !== title);
        const summaryChatNeedsUpdate = Boolean(summaryChat && summaryChat.title !== title);
        if (!sessionNeedsUpdate && !chatNeedsUpdate && !summaryChatNeedsUpdate)
            return;
        const modifiedAt = new Date().toISOString();
        if (sessionNeedsUpdate || origin) {
            const envelope = this.store.apply(sessionResource, {
                type: "session/titleChanged" /* ActionType.SessionTitleChanged */,
                title,
            }, origin);
            this.broadcastAction(envelope);
        }
        if (chat) {
            if (chat.state.title !== title) {
                this.store.putChat({
                    ...chat,
                    state: {
                        ...chat.state,
                        title,
                        modifiedAt,
                    },
                });
            }
            if (summaryChat && (summaryChat.title !== title || chatNeedsUpdate)) {
                const chatUpdatedEnvelope = this.store.apply(sessionResource, {
                    type: "session/chatUpdated" /* ActionType.SessionChatUpdated */,
                    chat: chat.resource,
                    changes: {
                        title,
                        modifiedAt,
                    },
                });
                this.broadcastAction(chatUpdatedEnvelope);
            }
        }
        const updatedSession = this.store.getSession(sessionResource);
        if (updatedSession) {
            this.broadcast('ahp-root://', 'root/sessionSummaryChanged', {
                channel: 'ahp-root://',
                session: sessionResource,
                changes: {
                    ...(isDefaultChat ? { title } : {}),
                    modifiedAt,
                    chats: updatedSession.state.chats.map((item) => ({
                        resource: item.resource,
                        title: item.title,
                        status: item.status,
                        modifiedAt: item.modifiedAt,
                        ...(item.changes === undefined ? {} : { changes: item.changes }),
                    })),
                },
            });
        }
    }
    repairSessionMetadata() {
        for (const session of this.store.listSessions(10_000, 0)) {
            const defaultChatUri = session.state.defaultChat ?? session.state.chats[0]?.resource;
            const defaultChat = defaultChatUri ? this.store.getChat(defaultChatUri) : undefined;
            let currentSession = session;
            if (defaultChat
                && currentSession.state.title
                && defaultChat.state.title === 'Chat'
                && currentSession.state.title !== 'Chat') {
                this.store.putChat({
                    ...defaultChat,
                    state: {
                        ...defaultChat.state,
                        title: currentSession.state.title,
                    },
                });
                this.store.apply(currentSession.resource, {
                    type: "session/chatUpdated" /* ActionType.SessionChatUpdated */,
                    chat: defaultChat.resource,
                    changes: {
                        title: currentSession.state.title,
                    },
                });
                currentSession = this.store.getSession(currentSession.resource) ?? currentSession;
            }
            if (defaultChat) {
                const nextStatus = computeSessionStatus(currentSession.state.status, currentSession.state.chats, defaultChat.state.status);
                if (currentSession.state.status !== nextStatus || currentSession.state.activity !== undefined) {
                    this.store.putSession({
                        ...currentSession,
                        state: {
                            ...currentSession.state,
                            status: nextStatus,
                            activity: undefined,
                        },
                    });
                }
            }
        }
    }
    syncChatSummary(sessionResource, chatResource) {
        if (!sessionResource)
            return;
        const chat = this.store.getChat(chatResource);
        if (!chat)
            return;
        const modifiedAt = new Date().toISOString();
        const envelope = this.store.apply(sessionResource, {
            type: "session/chatUpdated" /* ActionType.SessionChatUpdated */,
            chat: chatResource,
            changes: {
                status: chat.state.status,
                activity: chat.state.activity,
                modifiedAt,
            },
        });
        this.broadcastAction(envelope);
        const session = this.store.getSession(sessionResource);
        if (session) {
            const defaultChatUri = session.state.defaultChat ?? session.state.chats[0]?.resource;
            const defaultChatSummary = session.state.chats.find((item) => item.resource === defaultChatUri);
            const nextSessionStatus = computeSessionStatus(session.state.status, session.state.chats, defaultChatSummary?.status ?? chat.state.status);
            const inputNeededChat = session.state.chats.find((item) => (item.status & 24) === 24);
            const nextSessionActivity = inputNeededChat
                ? (inputNeededChat.activity ?? chat.state.activity)
                : (defaultChatSummary?.activity ?? chat.state.activity);
            if (session.state.status !== nextSessionStatus) {
                this.store.putSession({
                    ...session,
                    modifiedAt,
                    state: {
                        ...session.state,
                        status: nextSessionStatus,
                    },
                });
            }
            const afterStatus = this.store.getSession(sessionResource) ?? session;
            if (afterStatus.state.activity !== nextSessionActivity) {
                const activityEnvelope = this.store.apply(sessionResource, {
                    type: "session/activityChanged" /* ActionType.SessionActivityChanged */,
                    activity: nextSessionActivity,
                });
                this.broadcastAction(activityEnvelope);
            }
            const latestSession = this.store.getSession(sessionResource) ?? afterStatus;
            this.broadcast('ahp-root://', 'root/sessionSummaryChanged', {
                channel: 'ahp-root://',
                session: sessionResource,
                changes: {
                    status: latestSession.state.status,
                    activity: latestSession.state.activity,
                    modifiedAt,
                    ...(defaultChatSummary?.changes === undefined ? {} : { changes: defaultChatSummary.changes }),
                    chats: latestSession.state.chats.map((item) => ({
                        resource: item.resource,
                        title: item.title,
                        status: item.status,
                        modifiedAt: item.modifiedAt,
                        ...(item.changes === undefined ? {} : { changes: item.changes }),
                    })),
                },
            });
        }
    }`,
);

gatewaySource = replaceExact(
  gatewaySource,
  'gateway helper functions at end',
  `function asError(error) {`,
  `function computeSessionStatus(sessionStatus, chats, defaultChatStatus) {
    const promotedInputNeeded = chats.some((item) => (item.status & 24) === 24);
    const promotedError = chats.some((item) => (item.status & 2) !== 0);
    const baseBits = defaultChatStatus & 31;
    const activityBits = promotedInputNeeded ? 24 : promotedError ? 2 : baseBits;
    return (sessionStatus & ~31) | activityBits;
}
function extractExecErrorDetail(error) {
    const err = error;
    const parts = [err?.stderr, err?.stdout, err?.message]
        .filter((part) => typeof part === 'string' && part.trim().length > 0)
        .map((part) => part.trim());
    return parts[0] ?? 'Unknown error';
}
function formatAgyUsageMarkdown(data) {
    const rows = Array.isArray(data)
        ? data
        : (data && typeof data === 'object'
            ? (Array.isArray(data.quotas) ? data.quotas
                : Array.isArray(data.limits) ? data.limits
                    : Array.isArray(data.models) ? data.models
                        : Array.isArray(data.items) ? data.items
                            : undefined)
            : undefined);
    if (rows && rows.length > 0 && rows.every((row) => row && typeof row === 'object')) {
        const columns = [...new Set(rows.flatMap((row) => Object.keys(row)))].slice(0, 6);
        if (columns.length > 0) {
            const header = \`| \${columns.join(' | ')} |\`;
            const sep = \`| \${columns.map(() => '---').join(' | ')} |\`;
            const body = rows.map((row) => \`| \${columns.map((col) => formatUsageCell(row[col])).join(' | ')} |\`);
            return ['### Model Quota Usage', '', header, sep, ...body].join('\\n');
        }
    }
    return \`### Model Quota Usage\\n\\n\\\`\\\`\\\`json\\n\${JSON.stringify(data, null, 2)}\\n\\\`\\\`\\\`\`;
}
function formatUsageCell(value) {
    if (value === undefined || value === null)
        return '—';
    if (typeof value === 'object')
        return JSON.stringify(value).replace(/\\|/g, '\\\\|');
    return String(value).replace(/\\|/g, '\\\\|').replace(/\\r?\\n/g, ' ');
}
function asError(error) {`,
);

writeFileSync(gatewayPath, gatewaySource);
