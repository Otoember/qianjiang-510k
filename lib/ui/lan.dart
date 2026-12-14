import 'dart:math';

import 'package:flutter/services.dart';

import '../edition.dart';
import '../network/discovery.dart';
import '../network/invitation.dart';
import '../network/room.dart';
import '../local/session.dart';
import '../network/server.dart';
import 'kit.dart';

void roomDialog(BuildContext c, LocalSession session, {required bool host}) {
  if (!session.canHost && host) return;
  sheet<void>(
    c,
    host ? '创建房间' : '加入房间',
    _Connect(session, host),
    width: 590,
    fixed: true,
  );
}

Future<void> leaveNetwork(BuildContext c, LocalSession s) async {
  final host = s.isHost;
  final active = s.locked && !s.finished;
  if (await confirm(
    c,
    host ? '解散联机房间' : '退出联机房间',
    host
        ? '所有玩家会断开。未完成的比赛将丢失。'
        : active
        ? '退出后大家将无法继续这场比赛。暂时离开请保留此页面。'
        : '确认退出本房间？',
    host ? '解散房间' : '确认退出',
  )) {
    s.leaveLan();
  }
}

enum _Mode { wifi, remote, shared }

class _Connect extends StatefulWidget {
  const _Connect(this.session, this.host);
  final bool host;
  final LocalSession session;
  @override
  State<_Connect> createState() => _ConnectState();
}

class _ConnectState extends State<_Connect> {
  late final s = widget.session;
  late final host = widget.host;
  late String name = !host && !s.hasProfile && s.nick == '江上客'
      ? '江上客${100 + Random.secure().nextInt(900)}'
      : s.nick;
  final target = TextEditingController();
  bool busy = false, searching = false;
  _Mode mode = _Mode.wifi;
  List<String> ips = [];
  String ip = '', error = '';
  @override
  void initState() {
    super.initState();
    if (host) refresh();
  }

  @override
  void dispose() {
    target.dispose();
    super.dispose();
  }

  Future<void> refresh() async {
    setState(() {
      searching = true;
      error = '';
    });
    try {
      ips = await LanServer.addresses();
      ip = ips.firstOrNull ?? '';
    } catch (_) {
      ips = [];
      ip = '';
    }
    if (mounted) setState(() => searching = false);
  }

  Future<void> paste() async {
    FocusScope.of(context).unfocus();
    ClipboardData? data;
    try {
      data = await Clipboard.getData(Clipboard.kTextPlain);
    } on PlatformException {
      if (mounted) setState(() => error = '无法读取剪贴板，请在输入框中手动粘贴');
      return;
    }
    if (!mounted || busy) return;
    final text = data?.text?.trim() ?? '';
    setState(() {
      error = text.isEmpty ? '请先复制好友发来的邀请' : '';
      if (text.isNotEmpty) {
        target.value = TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        );
      }
    });
  }

  void progress(String text) {
    if (mounted) setState(() => error = text);
  }

  Future<void> open() async {
    if (busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = '';
    });
    try {
      final nick = name.trim();
      if (nick.isEmpty) throw const LanError('请输入昵称');
      LanRoom.validateName(nick);
      if (!host) {
        final invite = await Invitation.parse(target.text);
        if (invite.remote != null) {
          await s.openP2p(nick, invitation: invite.remote, progress: progress);
        } else if (invite.ip != null) {
          await s.joinLan(invite.ip!, invite.port!, invite.code, nick);
        } else {
          progress('正在同一 Wi-Fi 下找房间…');
          final found = await Discovery.find(invite.code);
          if (!mounted) return;
          await s.joinLan(found.ip, found.port, invite.code, nick);
        }
      } else {
        switch (mode) {
          case _Mode.shared:
            if (nick != s.nick) s.settings(nick, s.ascending, s.largeCards);
            s.create();
          case _Mode.wifi:
            if (ip.isEmpty) throw const LanError('请连接 Wi-Fi 或开启热点后刷新');
            await s.hostLan(ip, nick);
          case _Mode.remote:
            await s.openP2p(nick, progress: progress);
        }
      }
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          error = e is LanError ? e.message : '连接失败，请检查网络后再试';
          busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: ActionBody(
      action: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (error.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: label(error, color: gold, size: 14),
            ),
          Command(
            busy
                ? '正在连接…'
                : host
                ? '立即开房'
                : '立即加入',
            busy ? null : open,
            tone: Tone.flame,
          ),
        ],
      ),
      children: [
        Row(
          children: [
            Portrait(s.avatar ?? '0', d: 42),
            const SizedBox(width: 12),
            Expanded(
              child: TextFormField(
                enabled: !busy,
                initialValue: name,
                textInputAction: host
                    ? TextInputAction.done
                    : TextInputAction.next,
                scrollPadding: const EdgeInsets.symmetric(vertical: 16),
                maxLength: 6,
                onChanged: (v) => name = v,
                decoration: const InputDecoration(
                  labelText: '你的昵称',
                  counterText: '',
                  isDense: true,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (host) ...[
          Row(
            children: [
              for (final (value, icon, text) in [
                (_Mode.wifi, Icons.wifi_rounded, '同一 Wi-Fi'),
                (_Mode.remote, Icons.public_rounded, '远程联机'),
                if (!memberOnly) (_Mode.shared, Icons.groups_rounded, '共用设备'),
              ])
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Command(
                      text,
                      busy
                          ? null
                          : () => setState(() {
                              mode = value;
                              error = '';
                            }),
                      icon: icon,
                      height: 43,
                      tone: mode == value ? Tone.amber : Tone.glass,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          label(switch (mode) {
            _Mode.wifi => '连上同一 Wi-Fi 或热点，好友可扫码或用房间号加入。',
            _Mode.remote => '不在一起也能玩，开房后把邀请码发给好友。',
            _Mode.shared => '大家在这台设备上轮流出牌，点空位添加玩家。',
          }, size: 15),
          if (mode == _Mode.wifi)
            Row(
              children: [
                Expanded(
                  child: searching
                      ? label('正在查找网络…', color: muted)
                      : ips.isEmpty
                      ? label('请连接 Wi-Fi 或开启热点', color: gold)
                      : DropdownButton<String>(
                          value: ip,
                          isExpanded: true,
                          isDense: true,
                          items: [
                            for (final addr in ips)
                              DropdownMenuItem(
                                value: addr,
                                child: label(
                                  '本机地址   $addr',
                                  color: mint,
                                  size: 14,
                                ),
                              ),
                          ],
                          onChanged: busy
                              ? null
                              : (v) => setState(() => ip = v!),
                        ),
                ),
                IconButton(
                  tooltip: '刷新地址',
                  onPressed: busy || searching ? null : refresh,
                  icon: const Icon(Icons.refresh, color: mint),
                ),
              ],
            )
          else if (mode == _Mode.remote)
            Padding(
              padding: const EdgeInsets.only(top: 7),
              child: label('联机时对方能看到你的网络地址，请只邀请熟人。', color: muted, size: 13),
            ),
        ] else ...[
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: target,
                  enabled: !busy,
                  scrollPadding: const EdgeInsets.symmetric(vertical: 16),
                  enableSuggestions: false,
                  textInputAction: TextInputAction.done,
                  autocorrect: false,
                  onChanged: (_) {
                    if (error.isNotEmpty) setState(() => error = '');
                  },
                  onFieldSubmitted: (_) => open(),
                  decoration: const InputDecoration(
                    labelText: '房间号、邀请链接或邀请码',
                    hintText: '输入六位房间号，或粘贴邀请',
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Command(
                '粘贴',
                busy ? null : paste,
                tone: Tone.teal,
                width: 82,
                icon: Icons.content_paste_rounded,
              ),
            ],
          ),
          const SizedBox(height: 12),
          label('同一 Wi-Fi 可输六位房间号。远程请粘贴完整邀请码。', color: muted, size: 14),
          const SizedBox(height: 5),
          label('远程联机会让好友看到你的网络地址。', color: muted, size: 12),
        ],
      ],
    ),
  );
}

class NetworkPause extends StatelessWidget {
  const NetworkPause(this.s, {super.key});
  final LocalSession s;
  @override
  Widget build(BuildContext c) => ColoredBox(
    color: const Color(0xe6052023),
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.wifi_off_rounded, size: 44, color: gold),
          const SizedBox(height: 8),
          label('对局暂停', size: 27, brush: true, color: gold),
          const SizedBox(height: 8),
          label(
            s.connectionError.isEmpty
                ? '等待 ${s.offline.join('、')} 重连'
                : s.connectionError,
          ),
          const SizedBox(height: 18),
          Command(
            s.isHost ? '解散房间' : '退出房间',
            () => leaveNetwork(c, s),
            width: 148,
            tone: Tone.glass,
          ),
        ],
      ),
    ),
  );
}
