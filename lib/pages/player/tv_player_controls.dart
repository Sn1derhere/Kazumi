import 'package:flutter/material.dart';

/// A modal route keeps directional navigation away from the playing video.
/// Return the action first so that an episode picker or another dialog can
/// receive focus without leaving this menu underneath it.
class TvPlayerControls extends StatelessWidget {
  const TvPlayerControls({
    super.key,
    required this.playing,
    required this.danmakuOn,
    required this.speed,
    required this.skipSeconds,
    required this.hasEpisodePanel,
  });

  final bool playing;
  final bool danmakuOn;
  final double speed;
  final int skipSeconds;
  final bool hasEpisodePanel;

  @override
  Widget build(BuildContext context) {
    final buttons = [
      ('prev', Icons.skip_previous_rounded, '上一集'),
      (
        'playorpause',
        playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
        playing ? '暂停' : '播放',
      ),
      ('next', Icons.skip_next_rounded, '下一集'),
      ('superResolution', Icons.auto_awesome_rounded, '超分辨率'),
      ('toggledanmaku', Icons.subtitles_outlined, danmakuOn ? '关闭弹幕' : '打开弹幕'),
      if (hasEpisodePanel)
        ('episodes', Icons.video_library_outlined, '选集')
      else
        ('fullscreen', Icons.fullscreen_rounded, '全屏'),
      ('speeddown', Icons.remove_rounded, '减速'),
      ('speed1', Icons.speed_rounded, '恢复原速'),
      ('speedup', Icons.add_rounded, '加速'),
      ('skip', Icons.fast_forward_rounded, '跳过 $skipSeconds 秒'),
      ('danmakuSource', Icons.manage_search_rounded, '弹幕选源'),
      ('shader', Icons.tune_rounded, '着色器'),
    ];

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('播放控制  ·  $speed×', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 16),
          LayoutBuilder(builder: (context, constraints) {
            final columns = constraints.maxWidth < 336 ? 2 : 3;
            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (action, icon, label) in buttons)
                  SizedBox(
                    width: (constraints.maxWidth - 8 * (columns - 1)) / columns,
                    height: 52,
                    child: FilledButton.tonal(
                      autofocus: action == 'playorpause',
                      onPressed: () => Navigator.of(context).pop(action),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(children: [
                          Icon(icon),
                          const SizedBox(width: 8),
                          Text(label),
                        ]),
                      ),
                    ),
                  ),
              ],
            );
          }),
        ],
      ),
    );
  }
}
