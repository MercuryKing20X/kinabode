# 记忆盒 / Memory Box

## 中文

记忆盒格式 1 位于游戏数据目录 `memory-box/<稳定居民ID>/`，独立于世界文件。换外观或模型不改变居民 ID。这里记载当前实现的文件格式：

| 路径 | 内容 |
| --- | --- |
| `identity.json` | UTF-8 JSON：`version`、`resident_id`。 |
| `experiences/YYYY-MM.jsonl` | 按 UTC 月份存储。每行一条，有版本、稳定条目 ID、来源世界、时间、游戏日、地点、参与者、活动、心情、重要度、照片引用、可信度与原记忆本条目。旧资料没有独立实时时钟或游戏日时，保留可用的原时间，未知游戏日记为 0。 |
| `self.md` | 本地写出的当晚自我页，最多 480 字符。 |
| `likes.json` | 本地推导的钓鱼强度和「在成长／想念」状态。 |
| `photos/` 和 `photos.jsonl` | 已留存的照片预览与说明。此版本 ZIP 仍不包含图片。 |
| `forgotten.jsonl` | 删除时间和事件发生日期，不写 ID、标题或原文。 |

普通写入通过同目录临时文件替换。旧记忆本仍是兼容面板的读取来源，盒中写入只追加新 ID；玩家删除时重写相关月份并排除该条。启动时迁移保留的有效旧条目，旧文件不删除。原有签名 JSON 导出继续使用自己的 RSA 校验；记忆盒 ZIP 无签名，导入仅承认固定居民 ID、校验格式/体积，并只接收被动文字和白名单元数据。ZIP 中的原来源世界不会改成当前世界。此版本不支持完整往返恢复。

当前为纯本地检索，游戏在现有记忆本缓存上按最近、重要及场景相关打分，整张卡默认最多 2400 字符。没有 SQLite 或持久索引；缓存可从本地记录重新建立。独立工具只读，可从文件夹或 ZIP 列条目、搜索或输出简版卡片，例如 `python3 scripts/memory_box.py box.zip search fishing`。

尚未作为记忆盒真本接管：独立事实、关系、日记分卷和索引目录；整盒版本保留和恢复也未启用。旧面板继续保留原记录。

记忆本能从盒子补读缺失的旧分卷；两份都还在时，旧分卷仍承载兼容状态。遗忘标记对两边都生效。日记中的本地经历可逐条忘掉，其他段落和当日无关内容保留；无法按段划分来源的模型文字仍整段撤下。重开时按遗忘标记补做未完成的清理。新共同钓鱼提醒只认实际共同下竿的收鱼地点，附近识别范围八格；共同餐提醒匹配原营火。没有可验证的地点时，不用地区或名字猜测。

## English

Version 1 lives in `memory-box/<stable-resident-id>/` in the game data directory, separately from the world file. Changing the resident's appearance or model leaves the ID intact.

| Path | Contents |
| --- | --- |
| `identity.json` | UTF-8 JSON containing `version` and `resident_id`. |
| `experiences/YYYY-MM.jsonl` | One row per retained entry, partitioned by UTC month. Rows contain version, stable entry ID, source world, timestamps, game day, place, participants, activity, mood, importance, photo reference, credibility and the original notebook entry. Legacy rows keep available timestamps; unknown game days may be zero. |
| `self.md` | Local evening self page, up to 480 characters. |
| `likes.json` | Derived fishing interest and its growing/missing state. |
| `photos/` and `photos.jsonl` | Retained photo previews and captions. Images are not yet included in ZIP packages. |
| `forgotten.jsonl` | Forget time and the date of the event, without its ID, title or text. |

Writes replace a same-directory temporary file. The existing notebook still supplies the compatibility panels. The box adds new IDs and rewrites the affected month on forgetting. Startup imports retained valid notebook entries and leaves the old files intact. Signed JSON notebook packages retain their existing RSA verification. Box ZIP files are unsigned; imports validate identity, structure and size, and accept passive text and allowlisted metadata only. Original source world IDs remain intact. This is not a lossless restore format yet.

Retrieval ranks entries from the existing notebook cache by recency, importance and scene relevance. The default serialized card limit is 2,400 characters. There is no persistent index or SQLite dependency. The standalone tool is read-only and lists, searches or prints a simplified card from a folder or ZIP: `python3 scripts/memory_box.py box.zip search fishing`.

Separate fact, relationship, diary and index stores, daily versions and restore are not implemented in this format yet. The existing panels retain their original records.

The notebook can recover missing legacy entries from the box. When both copies exist, the legacy entry still carries compatibility state. Forget markers apply to both copies and startup replays interrupted cleanup. Individual experiences can be forgotten directly within a local diary page; unrelated parts remain. Unsegmented model writing is withdrawn as a whole if a source is revoked. New shared-fishing recalls require a real shared fishing receipt and proximity within eight tiles of its recorded location. Meal recalls match the original campfire. Neither guesses a place from names or region alone.
