# 我的 AI / My AI

1. 从开始页或岛内打开「我的 AI」。MCP 标签内选择 Codex、Claude Code 或通用客户端；API 标签配置兼容 OpenAI 的直连；其他标签配置 Ollama。选择要连接的居民。开始页只保存选择。
2. 在岛内开门并复制客户端配置，在自己的终端执行。配置未加载时，按客户端提示重新打开会话。游戏不代替客户端启动模型或审批工具。
3. 用「复制给 Agent」取得认领说明。游戏只在实际认领后显示「已认领」。Agent 必须调用 `events` 取走私聊，再用同一个 `message_id` 调用 `reply`。接入不会自动唤醒会话。

The title screen saves the client and resident selection. On the island, open the door, copy the setup command for your client, and run it in your own terminal. Use the copied agent instructions to claim the resident. A private message stays queued until the agent fetches it with `events`; it replies using `reply` with the original message ID.

See the [local MCP/HTTP contract](WORLD_DOOR.md). Only direct API and Ollama connections explicitly saved from the new panel start on entry. The older one-shot CLI selection is not restored.
