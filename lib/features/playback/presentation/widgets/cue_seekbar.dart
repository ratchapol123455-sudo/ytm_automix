import 'package:material_ui/material_ui.dart';

import '../../../../core/utils/duration_formatter.dart';

class CueSeekbar extends StatelessWidget {
  const CueSeekbar({
    super.key,
    required this.position,
    required this.duration,
    required this.onSeek,
    this.vocalStart,
    this.outroTrigger,
  });

  static const Color vocalMarkerColor = Color(0xFF34D399);
  static const Color outroMarkerColor = Color(0xFFF59E0B);

  final Duration position;
  final Duration duration;
  final ValueChanged<Duration> onSeek;
  final Duration? vocalStart;
  final Duration? outroTrigger;

  @override
  Widget build(BuildContext context) {
    final maxMs = duration.inMilliseconds > 0
        ? duration.inMilliseconds.toDouble()
        : 1.0;
    final posMs = position.inMilliseconds.toDouble().clamp(0.0, maxMs);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        SizedBox(
          height: 36,
          child: LayoutBuilder(
            builder: (context, constraints) {
              const horizontalPad = 16.0;
              final trackWidth =
                  (constraints.maxWidth - horizontalPad * 2).clamp(1.0, double.infinity);

              double offsetFor(Duration d) {
                final ratio = (d.inMilliseconds / maxMs).clamp(0.0, 1.0);
                return horizontalPad + ratio * trackWidth;
              }

              return Stack(
                alignment: Alignment.center,
                children: <Widget>[
                  if (vocalStart != null && duration > Duration.zero)
                    Positioned(
                      left: offsetFor(vocalStart!) - 2,
                      top: 6,
                      bottom: 6,
                      child: Container(
                        width: 4,
                        decoration: BoxDecoration(
                          color: vocalMarkerColor,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  if (outroTrigger != null && duration > Duration.zero)
                    Positioned(
                      left: offsetFor(outroTrigger!) - 2,
                      top: 6,
                      bottom: 6,
                      child: Container(
                        width: 4,
                        decoration: BoxDecoration(
                          color: outroMarkerColor,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 3,
                      thumbShape:
                          const RoundSliderThumbShape(enabledThumbRadius: 6),
                      overlayShape:
                          const RoundSliderOverlayShape(overlayRadius: 14),
                    ),
                    child: Slider(
                      value: posMs,
                      max: maxMs,
                      onChanged: (v) =>
                          onSeek(Duration(milliseconds: v.round())),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Text(
                formatDuration(position),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (vocalStart != null) ...<Widget>[
                    const _MarkerDot(color: vocalMarkerColor),
                    const SizedBox(width: 4),
                    Text(
                      'Vocal ${formatDuration(vocalStart)}',
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                    const SizedBox(width: 10),
                  ],
                  if (outroTrigger != null) ...<Widget>[
                    const _MarkerDot(color: outroMarkerColor),
                    const SizedBox(width: 4),
                    Text(
                      'Outro ${formatDuration(outroTrigger)}',
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  ],
                ],
              ),
              Text(
                formatDuration(duration),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MarkerDot extends StatelessWidget {
  const _MarkerDot({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}