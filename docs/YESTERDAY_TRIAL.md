# Yesterday trial / 她记得昨天

This local pilot is enabled with `HABITAT_YESTERDAY_TRIAL=1`. It covers one pair
(`codex` and `companion-2`) on the main island. The initiator can choose the
outing when idle, using a retained game fact from exactly the previous day in
the same world. Only a catch made while both residents were actually fishing
near each other supplies this fact. Imported or forgotten entries do not
qualify. The destination is the retained shore coordinate, checked against
the current map.

The original invitation and World routes handle the outing; a busy recipient
can decline without surrendering her route. There is one attempt per day
within a session, and no invitation or route survives a reload. This is a
playtest gate, not a new save field. The pilot does not start fishing, move the
human, spend resources or request a model turn.

专项检查从隔离新档开始，通过真实下竿取得共同钓鱼记忆。用原时间推进到第二天，
实际围炉吃饱，走正常保存。分别用同一份起点验证保留记忆、忘掉条目和小蓝正忙。
录屏用 Godot 真窗口跟拍；画面由测试驱动推进，没有修改玩家档。
