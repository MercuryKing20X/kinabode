# 我的 AI / My AI

请按[三步连接说明](AI_CONNECTION.md)开始。 / Start with the [three-step connection guide](AI_CONNECTION.md).

开始页和岛内共用卡片式面板：四种来源同屏，勾选居民与实际接入状态分别显示。岛内右上角指示和面板使用同一份连接状态；本机 MCP 仍在独立折叠区。 / The title screen and island share the same card layout. Resident selections are separate from actual connection status. The island indicator and panel use the same connection state; local MCP has its own expandable section.

「测试连接」独立验证所选来源，不改变居民绑定。点「住进来」才开始生成居民打算，可在右上角查看状态并重接。首次请求和测试最多等待 90 秒，已接通后的请求最多 60 秒。 / Test Connection checks your provider without changing residents. Move In starts the resident’s planning; the island status shows progress and reconnection options. First and test requests wait up to 90 seconds; later requests wait up to 60 seconds.

开发时用假进程和临时游戏目录。协议集成请见[高级](AI_CONNECTION.md#高级--advanced)。 / Use fake processes and temporary game data for development. See [Advanced](AI_CONNECTION.md#高级--advanced) for integration.

从开始页保存的选择进岛后生效。岛内面板分别显示当前行动和最近一次执行器回执；收到打算不代表行动完成。使用「我的 AI」的伙伴会在原私聊频道回复，即使玩家切到了别的频道。私聊请求只包含该频道的近期记录，不派发动作；停止或换源会撤销待发请求。群聊和旧连接的其他玩法仍保留原入口。

Title-screen selections take effect on entering the island. The panel shows the current action separately from the last executor receipt. Private replies from My AI return to the original channel even if the player switches channels. The request contains only recent history from that private channel and cannot start actions. Stopping or changing the provider revokes the request. Group chat and other legacy features retain their existing paths.

选 Codex 或 Claude Code 时，「我的 AI」先检查本机登录状态，最多等 5 秒，不调用模型。提示未登录时可复制命令，登录后点「重新检查」。查不到状态时仍可测试连接。 / My AI checks local sign-in when you choose Codex or Claude Code, with a five-second deadline and no model call. If asked to sign in, copy the command and then select **Check again**. You can still test the connection if the check can't determine your status.
