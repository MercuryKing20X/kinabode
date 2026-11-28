# 我的 AI / My AI

开始页和岛内使用同一个 MCP 面板。选 Codex、Claude Code 或其他 MCP 客户端，并选一位居民。开始页保存选择；岛内可以开门、复制客户端配置和 Agent 指令，也可以关门。复制不会执行命令或启动模型。

右上角和面板共用世界门状态：未开门、等待 Agent、已认领、已离开。认领后可见客户端名称、行动回执和当前私聊状态。取件响应发完才显示「等回复」；同一租约用原消息 ID 回答一次。停止、释放或断开会取消未回复的消息。保持 Agent 窗口打开不会自动唤醒它。

The title and island share the same MCP panel. Select a client and resident, then open the door on the island. The panel and HUD show lease status, and the panel shows action receipts and private-message delivery. Fetching a message does not start a new agent turn on its own.

详见 [接入步骤](AI_CONNECTION.md) 和 [协议](WORLD_DOOR.md)。本次迁移只包含主页面和私聊；旧群聊、模型棋局和陪伴功能仍保留。
