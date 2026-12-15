import '../audio/game_audio.dart';
import 'kit.dart';

class SoundButton extends StatelessWidget {
  const SoundButton({super.key});

  @override
  Widget build(BuildContext context) => Command(
    '声音',
    () {
      final audio = GameAudio.current;
      if (audio == null) return;
      sheet<void>(
        context,
        '音乐与音效',
        StatefulBuilder(
          builder: (c, refresh) {
            Widget control(bool music) {
              final v = music ? audio.musicVolume : audio.effectsVolume;
              void change(double x) => refresh(() => audio.volume(music, x));
              void save() {
                audio.save();
                if (!music) audio.effect(Cue.ready);
              }

              return Row(
                children: [
                  IconButton(
                    tooltip: v == 0 ? '开启' : '静音',
                    onPressed: () {
                      change(
                        v > 0
                            ? 0
                            : music
                            ? .26
                            : .58,
                      );
                      save();
                    },
                    icon: Icon(
                      v == 0
                          ? Icons.volume_off_rounded
                          : music
                          ? Icons.music_note_rounded
                          : Icons.volume_up_rounded,
                      color: v == 0 ? muted : gold,
                    ),
                  ),
                  label(music ? '背景音乐' : '游戏音效', size: 15),
                  Expanded(
                    child: Slider(
                      value: v,
                      activeColor: mint,
                      inactiveColor: line,
                      onChanged: change,
                      onChangeEnd: (_) => save(),
                    ),
                  ),
                  SizedBox(
                    width: 44,
                    child: label(
                      '${(v * 100).round()}%',
                      size: 14,
                      color: gold,
                    ),
                  ),
                ],
              );
            }

            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (audio.scene.music != null)
                  label(
                    '当前曲目 · ${audio.scene.music!.title}',
                    color: mint,
                    size: 14,
                  ),
                const SizedBox(height: 8),
                control(true),
                control(false),
                const SizedBox(height: 6),
                label('轻点图标可静音，音量自动保存在本机', size: 13, color: muted),
              ],
            );
          },
        ),
      );
    },
    icon: Icons.volume_up_rounded,
    tone: Tone.glass,
    width: 90,
    height: 36,
    size: 14,
  );
}
