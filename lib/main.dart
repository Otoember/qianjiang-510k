import 'dart:async';
import 'dart:math';

import 'audio/game_audio.dart';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'edition.dart';
import 'access/phone_issuer.dart';
import 'access/host_access.dart';
import 'local/session.dart';
import 'mods/card_counter.dart';
import 'ui/card_counter.dart';
import 'ui/hall.dart';
import 'ui/kit.dart';
import 'ui/lan.dart';
import 'ui/room.dart';
import 'ui/table.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  final access = memberOnly ? HostAccess(HostVault()) : null;
  await access?.refresh();
  final session = LocalSession(
    store: SharedPreferencesAsync(),
    counter: await CardCounterMod.installed(),
    access: access,
    issuer: memberOnly ? null : await localIssuer(),
  );
  await session.load();
  runApp(QianjiangApp(session, audio: GameAudio(session)));
}

class QianjiangApp extends StatelessWidget {
  const QianjiangApp(this.session, {super.key, this.font, this.audio});
  final GameAudio? audio;
  final LocalSession session;
  final String? font;
  @override
  Widget build(BuildContext c) => MaterialApp(
    title: appTitle,
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      brightness: Brightness.dark,
      fontFamily: font,
      colorScheme: const ColorScheme.dark(
        primary: gold,
        secondary: mint,
        surface: ink,
        onSurface: paper,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: deep,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    home: Focus(
      autofocus: true,
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.escape &&
            session.scene != Scene.hall) {
          Navigator.maybePop(node.context!);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: _Game(session, audio),
    ),
  );
}

class _Game extends StatefulWidget {
  const _Game(this.s, this.audio);
  final GameAudio? audio;
  final LocalSession s;
  @override
  State<_Game> createState() => _GameState();
}

class _GameState extends State<_Game> with WidgetsBindingObserver {
  bool _keepingScreenOn = false;
  void _checkScreen() {
    final active = widget.s.online && widget.s.scene != Scene.hall;
    if (_keepingScreenOn == active) return;
    _keepingScreenOn = active;
    const OptionalMethodChannel('qianjiang/room')
        .invokeMethod<void>('keepScreenOn', active);
  }

  @override
  void initState() {
    super.initState();
    unawaited(widget.audio?.start());
    WidgetsBinding.instance.addObserver(this);
    widget.s.addListener(_checkScreen);
    _checkScreen();
  }

  @override
  void dispose() {
    unawaited(widget.audio?.dispose());
    WidgetsBinding.instance.removeObserver(this);
    widget.s.removeListener(_checkScreen);
    if (_keepingScreenOn) {
      const OptionalMethodChannel('qianjiang/room')
          .invokeMethod<void>('keepScreenOn', false);
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    widget.audio?.foreground(state == AppLifecycleState.resumed);
    if (state != AppLifecycleState.resumed) widget.s.cover();
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.resumed) {
      widget.s.background(state == AppLifecycleState.paused);
    }
  }

  @override
  Widget build(BuildContext c) => ListenableBuilder(
    listenable: widget.s,
    builder: (c, _) {
      final s = widget.s;
      final table = s.scene == Scene.table || s.scene == Scene.result;
      final page = switch (s.scene) {
        Scene.hall => Hall(s),
        Scene.room => Room(s),
        Scene.table || Scene.result => GameTable(s),
      };
      return PopScope(
        canPop: s.scene == Scene.hall,
        onPopInvokedWithResult: (popped, result) {
          if (popped) return;
          switch (s.scene) {
            case Scene.table:
              quitTable(c, s);
            case Scene.room:
              if (s.online) {
                leaveNetwork(c, s);
              } else {
                s.lobby();
              }
            case Scene.result:
              if (s.online && (!s.isHost || !s.canHost)) {
                leaveNetwork(c, s);
              } else {
                s.returnRoom();
              }
            case Scene.hall:
              break;
          }
        },
        child: Scaffold(
          backgroundColor: deep,
          resizeToAvoidBottomInset: false,
          body: Stack(
            fit: StackFit.expand,
            children: [
              Image.asset(
                'assets/images/lake.png',
                fit: BoxFit.cover,
                excludeFromSemantics: true,
              ),
              if (table)
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      radius: .86,
                      colors: [
                        Color(0xf4217662),
                        Color(0xf709453f),
                        Color(0xff041d23),
                      ],
                    ),
                  ),
                )
              else if (s.scene != Scene.hall)
                const ColoredBox(color: Color(0x88031b21))
              else
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Color(0x33001c22),
                        Color(0x16001c22),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),

              SafeArea(
                child: LayoutBuilder(
                  builder: (context, box) {
                    if (box.biggest.isEmpty) return const SizedBox.shrink();
                    if (box.maxHeight > box.maxWidth) {
                      return Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.screen_rotation,
                              size: 52,
                              color: gold,
                            ),
                            const SizedBox(height: 12),
                            label('请横屏使用', size: 24, brush: true),
                          ],
                        ),
                      );
                    }
                    final scale = min(box.maxWidth / 710, box.maxHeight / 385);
                    final w = min(box.maxWidth / scale, 1020.0);
                    final content = FittedBox(
                      fit: BoxFit.contain,
                      child: MediaQuery.withClampedTextScaling(
                        maxScaleFactor: 1.05,
                        child: SizedBox(
                          width: w,
                          height: 385,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 4,
                            ),
                            child: ExcludeFocus(
                              excluding: s.paused,
                              child: IgnorePointer(
                                ignoring: s.paused,
                                child: page,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                    return Theme.of(context).platform == TargetPlatform.windows
                        ? SizedBox.expand(child: content)
                        : Center(child: content);
                  },
                ),
              ),
              if (desktopTable && s.counter != null)
                SafeArea(child: FloatingCounter(s, key: ObjectKey(s))),
              if (s.paused)
                if (s.waitingForNetwork) NetworkPause(s) else TablePause(s),
            ],
          ),
        ),
      );
    },
  );
}
