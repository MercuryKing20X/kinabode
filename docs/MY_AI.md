# 我的 AI / My AI

开始页和岛内共用「我的 AI」面板。三个标签是 MCP、API、其他。Codex、Claude Code 和通用客户端归在 MCP；API 使用兼容 OpenAI 的地址；其他提供本机 Ollama。左侧选择居民，右侧显示所选方式的设置。开始页保存选择，岛内可开门或连接。复制 MCP 配置不会执行命令或启动模型。

右上角和面板共用世界门状态：未开门、等待 Agent、已认领、已离开。认领后可见客户端名称、行动回执和当前私聊状态。取件响应发完才显示「等回复」；同一租约用原消息 ID 回答一次。停止、释放或断开会取消未回复的消息。保持 Agent 窗口打开不会自动唤醒它。

The title and island share the My AI panel. Codex and Claude Code are under MCP; compatible endpoints are under API, and Ollama is under Other. The panel and HUD show connection status. For MCP, the panel also shows action and message receipts. Fetching a message does not start a new agent turn on its own.

详见 [接入步骤](AI_CONNECTION.md) 和 [协议](WORLD_DOOR.md)。本次迁移只包含主页面和私聊；旧群聊、模型棋局和陪伴功能仍保留。
