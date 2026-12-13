# 引擎架构

应用通过 `lib/qianjiang_510k.dart` 使用引擎。核心目录不导入 Flutter、网络或数据库。房主创建一场比赛的权威实例，界面只读取视图、提交操作。

| 目录 | 职责 |
|---|---|
| core/cards | 实体牌表、点数、分值、发牌。使用 Dart 的 Fisher–Yates 洗牌和安全随机源。 |
| core/config | 不可变 RuleConfig，保存方向、场次、组队、比较顺序、喜钱和版本。 |
| core/rules | Play.recognize 按实体去重、同点计数、花色及连续性识别。Play.beats 比较两手。 |
| core/scoring | ScoreBook 维护本局分项和逐笔明细，GameResult 固化局末结果。 |
| core/game_engine | GameEngine 管整场、准备和权限。Deal 维护本局手牌、出牌顺序、牌权和结算。 |
| core/state | GameView、TablePlay、报单报双标志、阶段和拒绝原因。 |

## 本地界面

- lib/main.dart 负责横屏、安全区、前后台遮牌和页面切换。lib/ui 中 hall、room、console、table、result 对应大厅、房间、控制台、牌桌和结算。kit、info、cards 提供通用控件、弹窗和扑克牌绘制。
- lib/local/session.dart 管理同机座位、房间号、准备、跨局生命周期和本机存储。房主开局时创建 GameEngine，每次只将当前玩家的 GameView 交给牌桌。点击座位仅切换本机操作者，不能用作网络鉴权。
- lib/core/rules/suggestions.dart 根据当前视图枚举同点组合、连牌、510K、王炸。通过 Play.recognize 与 Play.beats 过滤并去重，优先可直接走完的组合。提交仍需经过 GameEngine.play。交接只显示已出的公开牌和提示。
- 用户偏好和最近 100 局的战绩通过 shared_preferences 保存。history.dart 兼容旧版结算摘要。0.4.1 起保留分项、座位、内置头像编号和正式入账的加分事件，排除待抓分、牌面和照片。运行时房间、手牌和逐笔账单没有持久化。同机房间直接点空位入座。联机房二维码编码完整邀请。`lib/local/presets.dart` 以房主为起点记住 AI 席位和管理员选项。`profile.dart` 支持内置头像和本机选图，归一化后只存本人缩略图。

## 局域网

- `lib/ui/lan.dart` 负责按方式开房、统一加入入口和暂停提示。`invitation.dart` 解析房间号、邀请链接和远程邀请码，`discovery.dart` 处理同网查找。联机时 LocalSession 持有当前玩家的固定身份，页面切换由房主快照决定。联机时 Android 窗口在前台保持亮屏。应用切至后台时遮牌，暂停连接，恢复后用原凭据重新同步。
- `lib/network/server.dart` 托管网页和 WebSocket，管理凭据、连接与序列号。房主界面用回环连接访问同一服务。原生客人用 `peer.dart`，网页客人用 `assets/guest.html`。后者由房主随应用资源一起提供，无外部脚本和资源依赖。
- `room.dart` 按连接绑定的身份串行调用唯一 GameEngine，管理座位、离线集合和房间阶段。`wire.dart` 统一编解码规则、公开动作、每人私有快照及账单。原始手牌留在房主。组队和玩法仍由核心层定义。
- 游戏进度在房主内存中保存。网络重连与进程重启是两种情况。当前能恢复前者，无法在房主进程被杀后还原进度。详见[协议](NETWORK_PROTOCOL.md)。

## 异地 P2P

- `network/pipe.dart` 定义有序消息接口。局域网使用 WsPipe，异地使用 RtcPipe。GameHub 统一处理连接身份、重复操作、离线暂停和单人快照，LanServer 只补充 HTTP、WebSocket 接入及地址发现。房主界面保留本机回环连接。
- `broker.dart` 提供可替换的 MQTT 工厂。`signaling.dart` 处理临时密钥、主题和加密信令。`p2p.dart` 管房主监听和客人拨号。`rtc.dart` 负责数据通道、ICE、分帧、心跳和资源释放。生产端注入 flutter_webrtc，浏览器测试注入 dart_webrtc，二者共享协商和对局协议。
- 用户从大厅明确选择 P2P 才连接公共服务。原生端在活动房间内保持亮屏。程序退后台关闭当前玩家连接，恢复后重建连接并核验本局身份。参见[联机协议](NETWORK_PROTOCOL.md)。

## 状态转移

| 起点 | 输入和条件 | 结果 |
|---|---|---|
| waiting / betweenGames | 玩家齐备、在线并准备，房主 start | playing，新发牌、抽先手、清空准备 |
| playing | 合法出牌，仍有手牌 | 清过牌状态，记喜钱和待结分，切到下一在场玩家 |
| playing | 跟牌时过牌 | 跳过走完者，轮回最后出牌者则收桌 |
| playing | 出完，对家未走 | 立即收桌，对家自由出牌 |
| playing | 出完，对家已走 | 当手收桌、记奖励、余牌作废，进入 betweenGames 或 ended |
| playing | 任意玩家断开 | paused，保存牌权、桌面及账单，拒绝出牌和过牌 |
| paused | 所有离线者均经房主确认同步 | playing，继续原牌权 |
| betweenGames | 手动模式下四人在线，房主 endMatch | ended，按累计总分比较 |

每场由房间层传入四个不同的非空玩家 ID 和房主身份。创建时锁定配置与座位。返回房间后另建实例可开始新比赛。房主可赛前显式分配 AI 席，断线时保留原玩家。`lib/players/computer.dart` 仅从本人 GameView 和合法提示中决策。联机由 GameHub 计时，同机由 LocalSession 计时，执行前复核牌权与当前状态。测试注入随机源和时钟，正式对局使用默认值。

## 操作边界

- 先检查阶段、身份、轮次，再检查实体 ID、牌权、牌型及压制。全部通过后才扣牌和改分。非法操作返回 RuleViolation，包含可映射至界面提示的原因。
- 出牌返回不可变 TablePlay，末手清桌后也可展示。视图中 table 只保存当前轮，remaining 公开各家数量，callFor 根据数量返回报单或报双。ownHand 只含接收者手牌。
- 账单按列表顺序记录局次、轮次、UTC 时间、玩家、队伍、来源和分数。pending 行标记分牌来源，capture 行才计入队分。按局次与轮次关联两者。bomb 行含炸弹档位和实体，finish 行可结合名次还原奖励。
- history 与 cumulative 只含已完成局。四方视图的 cumulativeScores 同样只累计已完成局，gameOutcome 在局间或终局可读，matchOutcome 仅在整场结束后可读。旧快照不会随下一局改变。对局内存状态尚未持久化。
- 局间断开连接保留 betweenGames 和已结算的本局结果。有人离线时，start 和手动 endMatch 都会拒绝。离线者恢复后如要进入下一局须重新准备。
