import 'package:flutter/services.dart';

import '../access/grant.dart';
import '../local/session.dart';
import 'kit.dart';

void authorization(BuildContext c, LocalSession s) {
  sheet<void>(
    c,
    s.issuer == null
        ? '申请开房权限'
        : s.issuer!.needsBinding
        ? '绑定管理员手机'
        : '为成员授权',
    _AccessPanel(s),
    width: 490,
  );
}

class _AccessPanel extends StatefulWidget {
  const _AccessPanel(this.s);
  final LocalSession s;
  @override
  State<_AccessPanel> createState() => _PanelState();
}

class _PanelState extends State<_AccessPanel> {
  final input = TextEditingController();
  late final issuer = widget.s.issuer;
  int hours = 6;
  String message = '';
  bool busy = false, failed = false;
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  Future<void> run(Future<String> Function() action) async {
    if (busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      failed = false;
      message = '';
    });
    try {
      message = await action();
    } catch (e) {
      failed = true;
      message = e is AccessError ? e.message : '操作失败，请检查设备或剪贴板后重试';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  bool get delegating =>
      issuer != null &&
      issuer!.deviceRequest == null &&
      input.text.trim().startsWith('QJD1.');

  Future<String> submit() async {
    if (issuer != null) {
      if (issuer!.needsBinding) {
        await issuer!.bind(input.text, issuerKey);
        if (mounted) {
          Navigator.pop(context);
          toast(context, '绑定成功，请再次点授权为成员签发激活码');
        }
        return '';
      }
      if (delegating) {
        if (!await confirm(
          context,
          '授予手机长期签发权？',
          '仅绑定自己保管的完整版手机。绑定后可离线为任意成员生成激活码，无法远程撤销。',
          '确认绑定',
        )) {
          return '';
        }
        final cert = await issuer!.delegate(input.text);
        await Clipboard.setData(ClipboardData(text: cert));
        return '绑定凭证已复制，请粘贴到对应的完整版手机';
      }
      final code = await issuer!.sign(input.text, hours);
      await Clipboard.setData(ClipboardData(text: code));
      return '已复制 $hours 小时激活码，请发回申请人';
    }
    if (input.text.trim().isEmpty) throw const AccessError('请先粘贴管理员发来的激活码');
    await widget.s.access!.activate(input.text);
    if (mounted) Navigator.pop(context);
    return '';
  }

  @override
  Widget build(BuildContext c) {
    final binding = issuer?.needsBinding ?? false;
    final admin = issuer != null && !binding;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        label(
          binding
              ? '将绑定码交给管理员电脑，在「授权」中生成绑定凭证'
              : delegating
              ? '此操作会授予手机长期签发权，请核实设备'
              : admin
              ? issuer!.deviceRequest == null
                    ? '粘贴成员申请码，或本人的完整版手机绑定码'
                    : '粘贴成员申请码，成员版须为 0.4.18 或更高版本'
              : '① 复制申请码发给管理员，30 分钟内完成激活',
          size: 15,
          bold: true,
        ),
        const SizedBox(height: 10),
        if (!admin) ...[
          Command(
            binding ? '复制手机绑定码' : '复制申请码',
            busy
                ? null
                : () => run(() async {
                    final id = binding
                        ? issuer!.deviceRequest!
                        : await widget.s.access!.request();
                    await Clipboard.setData(ClipboardData(text: id));
                    return binding ? '绑定码已复制，请粘贴到管理员电脑' : '申请码已复制，请发给管理员';
                  }),
            icon: Icons.copy_rounded,
            height: 39,
          ),
          const SizedBox(height: 10),
        ],
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: input,
                enabled: !busy,
                autocorrect: false,
                enableSuggestions: false,
                onChanged: (_) => setState(() => message = ''),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: binding
                      ? '粘贴电脑生成的绑定凭证'
                      : admin
                      ? '成员申请码'
                      : '② 管理员发来的激活码',
                ),
              ),
            ),
            const SizedBox(width: 8),
            Command(
              '粘贴',
              busy
                  ? null
                  : () => run(() async {
                      final text = (await Clipboard.getData(
                        Clipboard.kTextPlain,
                      ))?.text;
                      if (text == null || text.trim().isEmpty) {
                        throw const AccessError('剪贴板里没有文字');
                      }
                      if (mounted) setState(() => input.text = text.trim());
                      return '';
                    }),
              width: 76,
              tone: Tone.glass,
            ),
          ],
        ),
        if (admin && !delegating) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              for (final h in grantHours)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Command(
                      '$h 小时',
                      busy
                          ? null
                          : () => setState(() {
                              hours = h;
                              message = '';
                            }),
                      tone: hours == h ? Tone.amber : Tone.glass,
                      height: 38,
                    ),
                  ),
                ),
            ],
          ),
        ],
        const SizedBox(height: 8),
        label(
          message.isNotEmpty
              ? message
              : binding
              ? '仅首次使用需绑定，之后可离线签发'
              : delegating
              ? '请勿将签发权授予普通成员'
              : admin
              ? '首次激活后计时，同一申请只能激活一次'
              : '仅限本机，激活后连续计时，重启手机需重新申请',
          color: message.isEmpty
              ? muted
              : failed
              ? const Color(0xffffa28d)
              : mint,
          size: 13,
        ),
        const SizedBox(height: 9),
        Command(
          binding
              ? '启用手机签发权限'
              : delegating
              ? '生成并复制绑定凭证'
              : admin
              ? '生成并复制激活码'
              : '激活开房权限',
          busy ? null : () => run(submit),
          icon: Icons.verified_user_outlined,
          tone: Tone.amber,
          height: 44,
        ),
      ],
    );
  }
}
