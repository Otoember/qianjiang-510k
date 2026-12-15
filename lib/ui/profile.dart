import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart'
    show
        DeviceOrientation,
        MethodChannel,
        MissingPluginException,
        PlatformException,
        SystemChrome;

import '../local/session.dart';
import '../players/avatar.dart';
import 'kit.dart';
import 'sound.dart';
import '../audio/game_audio.dart';

/// Re-encode only a center square. Original bytes, EXIF and paths stay local.
Future<String> thumbnail(Uint8List data) async {
  if (data.length > _maxBytes) throw const FormatException();
  final buffer = await ui.ImmutableBuffer.fromUint8List(data);
  try {
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    try {
      final side = min(descriptor.width, descriptor.height);
      if (side == 0 ||
          descriptor.width * descriptor.height > 64000000 ||
          max(descriptor.width, descriptor.height) > side * 12) {
        throw const FormatException();
      }
      const d = Avatar.size;
      final scale = d / side;
      final codec = await descriptor.instantiateCodec(
        targetWidth: (descriptor.width * scale).ceil(),
        targetHeight: (descriptor.height * scale).ceil(),
      );
      try {
        final photo = (await codec.getNextFrame()).image;
        try {
          final recorder = ui.PictureRecorder();
          final canvas = Canvas(recorder);
          canvas.drawColor(ink, BlendMode.src);
          canvas.drawImage(
            photo,
            Offset((d - photo.width) / 2, (d - photo.height) / 2),
            Paint()..filterQuality = FilterQuality.medium,
          );
          final picture = recorder.endRecording();
          final square = await picture.toImage(d, d);
          picture.dispose();
          try {
            final png = await square.toByteData(format: ui.ImageByteFormat.png);
            if (png == null) throw const FormatException();
            return Avatar.checked(
              Avatar.prefix +
                  base64Encode(
                    png.buffer.asUint8List(
                      png.offsetInBytes,
                      png.lengthInBytes,
                    ),
                  ),
            )!;
          } finally {
            square.dispose();
          }
        } finally {
          photo.dispose();
        }
      } finally {
        codec.dispose();
      }
    } finally {
      descriptor.dispose();
    }
  } finally {
    buffer.dispose();
  }
}

const _maxBytes = 16 * 1024 * 1024;

Future<Uint8List?> _openPhoto() async {
  if (Platform.isAndroid) {
    try {
      return await const MethodChannel('qianjiang/room')
          .invokeMethod<Uint8List>('pickPhoto', _maxBytes);
    } on MissingPluginException {
      // Older systems use the document picker below.
    }
  }
  final file = await openFile(
    acceptedTypeGroups: const [
      XTypeGroup(
        label: '图片',
        extensions: ['png', 'jpg', 'jpeg', 'webp'],
        mimeTypes: ['image/png', 'image/jpeg', 'image/webp'],
        uniformTypeIdentifiers: [
          'public.png',
          'public.jpeg',
          'org.webmproject.webp',
        ],
      ),
    ],
  );
  if (file == null) return null;
  if (await file.length() > _maxBytes) throw const FormatException();
  return file.readAsBytes();
}

Future<Uint8List?> _choosePhoto() async {
  if (!Platform.isAndroid && !Platform.isIOS) return _openPhoto();
  try {
    await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    await WidgetsBinding.instance.endOfFrame;
    return await _openPhoto();
  } finally {
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
  }
}

void preferences(BuildContext c, LocalSession s) {
  sheet<void>(c, '个人设置', _Profile(s), width: 730, fixed: true);
}

Future<void> sit(BuildContext c, LocalSession s, int pos) async {
  if (!s.allowJoin) {
    toast(c, '房主已暂停新玩家加入');
    return;
  }
  await sheet<void>(
    c,
    '第 ${pos + 1} 席 · 添加玩家',
    _Profile(s, seat: pos),
    width: 730,
    fixed: true,
  );
}

class _Profile extends StatefulWidget {
  const _Profile(this.s, {this.seat});
  final LocalSession s;
  final int? seat;
  @override
  State<_Profile> createState() => _ProfileState();
}

class _ProfileState extends State<_Profile> {
  late final s = widget.s;
  late final joining = widget.seat != null;
  late String name = joining ? '' : s.nick;
  late String? selected = joining
      ? Avatar.available(s.avatars.values, widget.seat!)
      : s.avatar;
  late bool asc = s.ascending, large = s.largeCards;
  bool busy = false;
  String? error;
  Future<void> pick() async {
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final bytes = await _choosePhoto();
      if (bytes == null || !mounted) return;
      selected = await thumbnail(bytes);
    } on PlatformException catch (e) {
      error = e.code == 'tooLarge' ? '图片超过 16 MB，请换一张' : '无法读取照片，请重新选择';
    } catch (_) {
      error = '请选择 16 MB 以内的 JPG、PNG 或 WebP 图片';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void save() {
    final n = name.trim();
    if (n.isEmpty ||
        n.runes.length > 12 ||
        RegExp(r'[\x00-\x1f\x7f]').hasMatch(n)) {
      setState(() => error = '请输入昵称');
      return;
    }
    if (joining) {
      if (s.seats.contains(n)) {
        setState(() => error = '该昵称已被使用');
        return;
      }
      s.join(widget.seat!, n, portrait: selected);
    } else {
      s.settings(n, asc, large, portrait: selected);
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final face = selected ?? '0';
    final roomy = MediaQuery.sizeOf(context).height >= 450;
    final desktop = !Platform.isAndroid && !Platform.isIOS;
    final choices = Column(
      children: [
        for (var row = 0; row < 3; row++)
          Padding(
            padding: EdgeInsets.symmetric(vertical: roomy ? 7 : 3),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                for (int i = row * 4; i < row * 4 + 4; i++)
                  Tooltip(
                    message: Avatar.names[i],
                    child: InkWell(
                      onTap: busy
                          ? null
                          : () => setState(() {
                              selected = '$i';
                              error = null;
                            }),
                      customBorder: const CircleBorder(),
                      child: Stack(
                        children: [
                          Portrait(
                            '$i',
                            d: roomy ? 62 : 48,
                            tint: face == '$i' ? gold : line,
                          ),
                          if (face == '$i')
                            const Positioned(
                              bottom: 0,
                              right: 0,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: gold,
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  Icons.check_rounded,
                                  color: deep,
                                  size: 18,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
    final profile = Column(
      children: [
        Row(
          children: [
            Portrait(face, d: roomy ? 76 : 52),
            const SizedBox(width: 10),
            Expanded(
              child: TextFormField(
                enabled: joining || s.code == null,
                initialValue: name,
                maxLength: 6,
                scrollPadding: const EdgeInsets.symmetric(vertical: 16),
                textInputAction: TextInputAction.done,
                onChanged: (v) => setState(() {
                  name = v;
                  error = null;
                }),
                onFieldSubmitted: (_) => FocusScope.of(context).unfocus(),
                decoration: InputDecoration(
                  labelText: joining || s.code == null ? '昵称' : '解散后可改昵称',
                  counterText: '',
                  isDense: true,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Command(
          busy
              ? '正在读取…'
              : desktop
              ? '从电脑选择图片'
              : '从相册选图',
          busy ? null : pick,
          height: roomy ? 44 : 36,
          icon: Icons.add_photo_alternate_outlined,
          tone: Tone.teal,
        ),
        if (!joining) ...[
          SwitchListTile(
            dense: true,
            visualDensity: VisualDensity.compact,
            title: const Text('手牌从小到大'),
            contentPadding: EdgeInsets.zero,
            value: asc,
            onChanged: (x) => setState(() => asc = x),
          ),
          SwitchListTile(
            dense: true,
            visualDensity: VisualDensity.compact,
            title: const Text('双排大字手牌'),
            contentPadding: EdgeInsets.zero,
            value: large,
            onChanged: (x) => setState(() => large = x),
          ),
        ],
      ],
    );
    return ActionBody(
      action: Row(
        children: [
          Expanded(
            child: label(
              error ?? (joining ? '选好头像，输入昵称即可入座' : '头像和昵称会显示给同桌玩家'),
              size: 13,
              color: error == null ? muted : gold,
            ),
          ),
          const SizedBox(width: 8),
          if (!joining && GameAudio.current != null) ...[
            const SoundButton(),
            const SizedBox(width: 8),
          ],
          Command(
            joining ? '确认入座' : '保存设置',
            busy ? null : save,
            width: 148,
            tone: Tone.amber,
          ),
        ],
      ),
      children: [
        LayoutBuilder(
          builder: (_, b) => b.maxWidth < (roomy ? 600 : 465)
              ? Column(children: [profile, const SizedBox(height: 12), choices])
              : Row(
                  children: [
                    Expanded(child: profile),
                    const SizedBox(width: 15),
                    Expanded(child: choices),
                  ],
                ),
        ),
      ],
    );
  }
}
