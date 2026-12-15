# 潜江 510K

四人、两副牌、对家组队的 Flutter 项目。支持同机轮流、同一 Wi-Fi / 热点和异地 WebRTC 直连。房主设备负责发牌、验证操作、计分与同步。

![大厅](docs/previews/windows-046/hall.png)

[房间](docs/previews/room.png) · [管理员设置](docs/previews/admin.png) · [玩法设置](docs/previews/console.png) · [换人交接](docs/previews/handoff.png) · [双排手牌](docs/previews/large.png) · [结算](docs/previews/result.png)

![收牌时的得分提示](docs/previews/windows-047/round.png)

[查看积分明细](docs/previews/windows-047/scores.png) · [无牌可接提示](docs/previews/windows-048/auto-pass.png)

## Windows 与安卓 0.4.25+31

[下载 0.4.25](https://github.com/Otoember/qianjiang-510k/releases/tag/v0.4.25) · [Windows 电脑版](https://github.com/Otoember/qianjiang-510k/releases/download/v0.4.25/510K-Windows-x64-0.4.25.zip) · [安卓完整版](https://github.com/Otoember/qianjiang-510k/releases/download/v0.4.25/510K-Android-arm64-full-0.4.25.apk) · [安卓成员版](https://github.com/Otoember/qianjiang-510k/releases/download/v0.4.25/510K-Android-arm64-member-0.4.25.apk)

0.4.25 延续第 4 版联机规则。标准和进阶 AI 按房间禁用项、牌型顺序和计分方式评估出牌。结算中点击「查看余牌」可返回摊牌画面，点「查看结算」返回。开启余牌计分时，牌桌标亮分牌，积分明细列出各人的 5、10、K 张数和得分。

本版新保存的战绩可在「战绩 → 查看详情 → 本局规则」查看当时的房间设置。「得分明细」优先显示终局加分。旧战绩缺少玩法记录时不提供回看入口。

和 AI 打牌时，点牌桌右上角的暂停键（Ⅱ），再点「继续游戏」从原来的剩余时间接着打。暂停会保留已选手牌，停止 AI 出牌、出牌倒计时和自动过牌。单人练习、含 AI 的共用设备对局都可使用。联机房有 AI 时仅房主能暂停和继续，纯真人对局保持原样。退出牌局会丢失未完成的进度。

Windows、安卓完整版和成员版均使用第 4 版规则协议。使用 0.4.23 及更早版本的玩家需要先更新才能加入新版房间。局域网网页访客可使用新版房主提供的页面。

房主开局前进入「玩法设置」，可调整炸弹与对子大小，禁用指定炸弹或普通牌型，分别开关喜钱和同队余牌计分。默认沿用原玩法。

例如要禁止一大一小的王炸，同时让五炸小于红心 510K，在「炸弹排序」关闭「王炸」，点「五炸」旁的上箭头一次，核对底部从小到大的顺序后点击「保存规则」。若还需调整计分，可以在保存前切换到「对局与计分」。开启「同队余牌计分」后，无论剩一人还是两人，手中的 5、10、K 都计入持有人所在队的余牌分。

场景切换时，旧曲保持播放至新曲就绪，再进行 1.65 秒等功率交叉淡化。结算前用 0.95 秒淡出。

队友仍压住桌面时，AI 优先让牌并缩短等待，保留拦截和直接走完的机会。详见[策略和对战记录](docs/ADVANCED_AI.md)。

大厅点「设置 → 声音」，对局中点「查看规则」，向下滚动至「声音」。背景音乐与游戏音效可分别调节，点扬声器或音符图标静音。音量保存在当前设备。浏览器访客页未加入音频。

| 场景 | 曲目 | 速度 |
|---|---|---|
| 大厅 | [湖上清风](assets/audio/lake.mp3) | 84 BPM |
| 房间 | [灯下等友](assets/audio/lantern.mp3) | 104 BPM |
| 对局 | [水巷行牌](assets/audio/river.mp3) | 96 BPM |
| 首家走完或剩余总牌数不超过 24 张 | [龙舟争先](assets/audio/race.mp3) | 124 BPM |

四首乐曲和 36 个事件音效均由 [合成脚本](tool/compose.py) 生成。项目已包含音频文件。重新生成时，在装有 NumPy、SciPy 和 FFmpeg 的环境中从项目根目录运行 `python tool/compose.py`。


[牌型提示](docs/previews/table-0410/play.png) · [头像报单](docs/previews/table-0410/single.png) · [头像报双](docs/previews/table-0410/double.png) · [八炸特效视频](docs/previews/table-0410/eight.mp4)

- Windows x64 版完整解压 ZIP 后运行文件夹内的 `qianjiang_510k.exe`，保留同目录的 DLL 和 data 文件夹。
- Android ARM64 版文件名中的 full 表示完整版，member 表示成员版。两款 APK 采用 release 模式构建并沿用 0.4.24 的调试签名。升级时请选用相同类型的 APK。
- 三个安装包的 [SHA-256 校验值](https://github.com/Otoember/qianjiang-510k/releases/download/v0.4.25/SHA256-0.4.25.txt) 与发布附件一一对应。原生 iOS 需 Mac 和 Xcode 构建。
- 参加联机的好友请使用同一版本。用手机浏览器扫房主的二维码也能参加同一 Wi-Fi 下的游戏。

## 安卓成员版

[加入房间](docs/previews/member-048/join.png)

完整版默认可以开房。成员版可用六位号、同网邀请链接或远程邀请码加入，支持准备、换座、战绩。成员版使用独立包名 `com.qianjiang.qianjiang_510k.member`，与完整版的资料和战绩分开保存。

### 完整版手机签发激活码

管理员首次使用安卓完整版时，在大厅右上角点「授权」→「复制手机绑定码」。在管理员 Windows 电脑点「授权」，粘贴绑定码，点「生成并复制绑定凭证」，核实手机归属并确认。把凭证粘回原手机，点「启用手机签发权限」。以后直接在手机点「授权」即可为成员签发 6、12 或 24 小时激活码。手机签发的激活码需要 0.4.18 及以上成员版，旧版请继续使用电脑签发。

电脑只签署手机公钥。手机使用独立的 Ed25519 密钥，种子在应用私有目录以 Android Keystore 的 AES-GCM 密钥加密保存，不随备份迁移。绑定凭证只能与原密钥配合使用，重装或清除数据后需要重新绑定。绑定是长期授权，离线无法远程撤销，手机不能继续转授。仅为自己保管的设备绑定，勿将成员申请码与手机绑定码混用。

### 临时开房

1. 成员从大厅点「申请开房权限」→「复制申请码」，将申请码私发给管理员。
2. 管理员在已绑定的完整版手机或持有签发密钥的 Windows 电脑打开「授权」，粘贴申请码，确认申请人，选 6、12 或 24 小时，点击「生成并复制激活码」，将激活码发回。
3. 成员在原手机粘贴激活码，点「激活开房权限」。申请码 30 分钟有效，激活后连续计时，可创建同一 Wi-Fi 或远程房间，并管理自己开的房间。单人练习及共用设备仅向完整版开放。
4. 大厅显示剩余时长。退出应用、锁屏、修改系统日期均不延长权限。手机重启、清除应用数据或重新安装后需重新申请。到期后可打完正在进行的一局，之后仍可加入其他房间。

授权不需要服务器，不支持撤销。申请记录由安卓系统密钥保护并排除备份，激活码只匹配当前安装中的一次申请。此机制面向正常使用的设备，不防修改程序、Root 后篡改数据或直接获取完整版。

管理员签发密钥保存在 Windows 当前账号的 `%LOCALAPPDATA%\Qianjiang510K\issuer.key`，请妥善离线备份。电脑只有与 `lib/access/issuer_public.dart` 公钥匹配时才显示授权入口。不要将私钥放进仓库、安装包或发给成员。更换密钥需重新构建并分发对应成员版。

在常规 Flutter 构建环境下执行以下命令可测试及构建成员版。省略 `QJ_MEMBER` 时默认构建普通完整版。

```powershell
flutter test --dart-define=QJ_MEMBER=true test/member_edition.dart
flutter build apk --release --target-platform android-arm64 --dart-define=QJ_MEMBER=true
```

## 选一种方式开局

| 想怎么玩 | 房主 | 好友 |
|---|---|---|
| 在同一 Wi-Fi 或热点 | 创建房间 → 同一 Wi-Fi → 立即开房 | 加入房间 → 输入六位号或粘贴邀请链接 → 立即加入。也可用相机扫码打开网页。 |
| 大家不在一起 | 创建房间 → 远程联机 → 立即开房 → 邀请 → 复制邀请码 | 加入房间 → 粘贴完整邀请码 → 立即加入 |
| 多人共用一台设备 | 创建房间 → 共用设备 → 立即开房 | 点「添加玩家」或空位，选择头像、输入昵称。轮到谁就把设备交给谁。 |
| 自己练习 | 单人练习 → 我准备好了 → 开始游戏 | 自动安排三名 AI，坐在对面的是队友。 |

单人练习开局前点左上角「回大厅」，就能重新选择创建房间、加入房间或单人练习。开局后点右上角「回大厅」，再点「确认退出」。Windows 也可以按 Esc，安卓可用系统返回。未完成的牌局不会保存，已结算的战绩会保留。共用设备返回大厅时会保留座位，房主可点「退出房间」切换模式。联机时房主解散房间会断开所有玩家。

好友房首次开房默认留给真人。等真人入座后，房主可点「管理员」为每个空位添加 AI，选择入门、标准或进阶，切换快速出牌、暂停新玩家加入或移除玩家。AI 自动准备，真人分别准备，房主点「开始游戏」。入门使用简单跟牌，标准使用公开信息记牌并规划整手，进阶在房主端读取四家手牌并与真人或 AI 队友配合。详见[三档 AI 策略](docs/ADVANCED_AI.md)。比赛期间不能换人。断线后等原玩家重连。

## 换头像和保存设置

- 点大厅左上角「编辑资料」，可选 12 款内置头像或导入自己的图片。导入后使用居中裁剪的 64×64 缩略图。入座时同桌玩家能看到头像和昵称，请选愿意分享的图片。
- 应用在本机记住昵称、头像、手牌显示、房主玩法和管理员设置。练习房和普通好友房分别保留 AI 偏好。加入好友的房间不会覆盖自己的开房玩法。若重开房间发现没有空位，请到「管理员」里清空 AI，并检查「允许新玩家加入」。
- 「玩法设置」可修改出牌时限、方向、组队、局数和喜钱。保存后真人重新准备，整场比赛锁定。手动场可在局间结束。
- 网页版在当前房主网址下尝试保存昵称和内置头像，换网址或浏览器可能需要重新选择。

## 读懂牌桌

等别人出牌时可以先选好手牌。别人出牌、过牌或一轮收桌后，原来的选择仍然保留。轮到你时，游戏按最新牌面判断能否出牌。右侧橙色「出牌」直接打出选牌。「过牌」在「清除」左边，没选牌时点一次即可，已选牌时可选「确认过牌」或「继续选牌」。倒计时照常进行。

想换队友时，在开局前选择「自由选座」，点「换座」查看每个位置对应的队友。联机也可直接点真人头像申请。对方同意后双方互换，所有真人重新准备。点「撤回申请」或「拒绝」可保留原座位。联机超过 30 秒未回应自动取消。与 AI 或空位直接交换。共用设备时请把设备交给对方确认。

每次轮到玩家默认有 30 秒。房主开局前点「玩法设置 → 出牌限时（秒）」，填写 5 到 300 的整数并保存。新房间会沿用设置。收分后 AI 会等中央提示展示完再领出。手里没有能压过桌面的牌时，只有本人会看到「无牌可接」，5 秒后自动过牌，也可直接点「过牌」。若有牌可接，仍按设定时限倒计时。右上角倒计时最后 5 秒变红。超时自动过牌，必须先出时自动出最小的一张。联机断线暂停，恢复后继续倒计时。多人共用设备时，点「查看手牌」才开始计时。

金色箭头指向刚出牌的座位，绿色亮框表示轮到谁出牌。AI 头像带橙色角标，剩两张亮橙色，剩一张亮红色。点手牌选中或取消，连续点「提示」切换出法。左上角并排显示两队比分。单局可直接看抓分和喜钱，多局可看累计分。点比分可查看两队分项和逐轮得分记录。收牌时，桌面中央显示收牌人、队伍和抓分，零分轮也会提示。下一手提前打出时，上一轮分数缩至桌面分旁。结算后可查看走牌顺序、抓分、喜钱和累计分。本机保留最近 100 局的战绩。

[编辑资料](docs/previews/windows-046/profile.png) · [加入房间](docs/previews/windows-046/join.png) · [练习房](docs/previews/windows-046/room.png) · [确认过牌](docs/previews/windows-046/pass.png) · [余牌提醒](docs/previews/warning.png) · [浏览器牌桌](docs/previews/guest.png)

## 查看战绩

打开大厅「战绩」，左右分别列出甲队和乙队，奖杯标出本局胜方。点击一条战绩查看两队抓分、喜钱、走牌奖励和出完牌顺序。多局比赛同时显示截至当时的累计比分，最后一局标明全场胜方。点「得分明细」查看每次加分的轮次、玩家和原因。旧版只显示当时保存的项目。自选照片不会写入战绩。

[战绩列表](docs/previews/history.png) · [详情](docs/previews/history-detail.png) · [逐轮得分](docs/previews/history-credits.png)

## 连接提示

- 六位房号仅用于同一 Wi-Fi 或热点。若找不到，请确认设备能互相访问。部分路由器会屏蔽查找请求，改粘贴邀请链接或扫码。手工输入也支持「地址:端口 六位房号」。局域网连接为明文，请选择可信网络。
- 远程联机需要完整邀请码，请私下发给熟人。受限网络可能无法连通，可更换网络。请保持应用前台，短暂断线后保留原应用或浏览器标签等待恢复。退出、关闭进程或房主离线可能导致比赛无法继续。
- [联机协议](docs/NETWORK_PROTOCOL.md)与[测试清单](docs/TEST_PLAN.md)记录了传输方式和验证范围。

界面使用原创水乡插画和 [Ma Shan Zheng](https://github.com/google/fonts/tree/main/ofl/mashanzheng) 字体，随项目保留 [SIL 开源字体许可证](assets/fonts/OFL.txt)。

## 本机复验

本机 Android 发布构建使用 JDK 21，以兼容 Android Lint。常规检查在 PowerShell 中执行以下命令。脚本优先使用项目内的 Flutter 3.50.3、Dart 3.14.3 和依赖缓存，退出时还原环境。无需启动模拟器。

```powershell
Set-Location 'C:\DesktopEN\510K'
.\tool\check.cmd --offline
```

新检出项目不含 `.tools`。准备带 Dart 3.14.3 或兼容版本的 Flutter 后运行 `.\tool\check.cmd`。其他系统依次运行 `flutter pub get`、`dart format --output=none --set-exit-if-changed lib test`、`flutter analyze --no-pub` 和 `flutter test --no-pub`。

## 本地四人测试

四个固定身份的测试玩家通过引擎公开接口准备、出牌和过牌。每次操作后检查四方公开信息和手牌归属，拒绝操作时还要检查账单没有变化。测试代码放在 [test/local](test/local)。练习对手的策略和管理员权限另见 [test/computer_test.dart](test/computer_test.dart)。

本机完成上方复验后，可单独运行四人场景。

```powershell
.\.tools\flutter\bin\flutter.bat --no-version-check test --no-pub -r expanded test/local
```

[测试清单与复现方法](docs/TEST_PLAN.md)列出了实发矩阵、固定终局、随机种子和未覆盖的网络条件。

## 引擎入口

```dart
import 'package:qianjiang_510k/qianjiang_510k.dart';

GameEngine startMatch(String host, List<String> seats, Set<String> readyIds) {
  final game = GameEngine(
    host: host,
    players: seats,
    rules: RuleConfig(direction: Direction.clockwise),
  );
  for (final id in readyIds) {
    game.setReady(id);
  }
  game.start(host);
  return game;
}
```

房主按已认证的连接身份调用 `play(playerId, cardIds)` 或 `pass(playerId)`。成功出牌返回 `TablePlay`，非法操作抛出带原因的 `RuleViolation`。用 `viewFor(playerId)` 构造该玩家的视图。每局的结算和账单保存在 `history`，当前局账单通过 `ledger` 读取。

- [规则与待确认项](docs/GAME_RULES.md)
- [架构与状态转移](docs/ARCHITECTURE.md)
- [联机协议](docs/NETWORK_PROTOCOL.md)
- [测试清单](docs/TEST_PLAN.md)
- [开发记录](docs/DEVELOPMENT_STATUS.md)
- [原始项目说明](docs/PROJECT_SPEC.md)
