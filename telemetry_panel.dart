import 'package:flutter/material.dart';

import '../../services/telemetry_service.dart';
import '../../theme/jarvis_theme.dart';
import 'glass_panel.dart';

/// Live telemetry header: battery, uplink, GPS, RAM and storage.
/// Tap anywhere on the panel to force a refresh.
class TelemetryPanel extends StatelessWidget {
  const TelemetryPanel({super.key, required this.telemetry});

  final TelemetryService telemetry;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: telemetry,
      builder: (BuildContext context, Widget? _) {
        final TelemetrySnapshot s = telemetry.snapshot;
        return GlassPanel(
          title: 'SYSTEM TELEMETRY',
          trailing: Text('TAP TO REFRESH', style: JarvisText.sub),
          onTap: telemetry.refreshNow,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(child: _batteryTile(s)),
                  const SizedBox(width: 12),
                  Expanded(child: _networkTile(s)),
                ],
              ),
              const SizedBox(height: 9),
              _GpsStrip(snapshot: s),
              const SizedBox(height: 9),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(child: _ramTile(s)),
                  const SizedBox(width: 12),
                  Expanded(child: _storageTile(s)),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

// ------------------------------------------------------------------ helpers

String _gb(int mb) => (mb / 1024).toStringAsFixed(1);

Color _loadColor(double fraction) {
  if (fraction >= 0.90) return JarvisColors.alert;
  if (fraction >= 0.75) return JarvisColors.amber;
  return JarvisColors.cyan;
}

Widget _batteryTile(TelemetrySnapshot s) {
  final int? pct = s.batteryPercent;
  Color color = JarvisColors.cyan;
  if (pct != null && !s.isCharging) {
    if (pct <= 15) {
      color = JarvisColors.alert;
    } else if (pct <= 30) {
      color = JarvisColors.amber;
    }
  }
  return _Tile(
    label: 'POWER CELL',
    value: pct == null ? '--%' : '$pct%',
    sub: s.chargingLabel,
    color: color,
    fraction: pct == null ? 0.0 : pct / 100.0,
    leading: Icon(
      s.isCharging ? Icons.bolt : Icons.battery_std,
      size: 15,
      color: color,
    ),
  );
}

Widget _networkTile(TelemetrySnapshot s) {
  final bool offline = s.link == LinkType.offline;
  final Color color = offline ? JarvisColors.alert : JarvisColors.cyan;
  final String sub;
  if (s.rssiDbm != null) {
    sub = '${s.rssiDbm} dBm';
  } else if (offline) {
    sub = 'NO CARRIER';
  } else if (s.signalLevel >= 0) {
    sub = 'SIGNAL ${s.signalLevel}/4';
  } else {
    sub = 'LINK ACTIVE';
  }
  return _Tile(
    label: 'UPLINK',
    value: s.linkLabel,
    sub: sub,
    color: color,
    leading: SignalBars(level: offline ? 0 : s.signalLevel, color: color),
  );
}

Widget _ramTile(TelemetrySnapshot s) {
  final int? total = s.ramTotalMb;
  final int? avail = s.ramAvailMb;
  if (total == null || avail == null || total <= 0) {
    return const _Tile(
      label: 'MEMORY',
      value: '--',
      sub: 'NO DATA',
      color: JarvisColors.cyan,
    );
  }
  final int used = total - avail;
  final double fraction = used / total;
  return _Tile(
    label: 'MEMORY',
    value: '${_gb(used)}/${_gb(total)} GB',
    sub: '${(fraction * 100).round()}% IN USE',
    color: _loadColor(fraction),
    fraction: fraction,
  );
}

Widget _storageTile(TelemetrySnapshot s) {
  final int? total = s.storageTotalMb;
  final int? free = s.storageFreeMb;
  if (total == null || free == null || total <= 0) {
    return const _Tile(
      label: 'STORAGE',
      value: '--',
      sub: 'NO DATA',
      color: JarvisColors.cyan,
    );
  }
  final int used = total - free;
  final double fraction = used / total;
  return _Tile(
    label: 'STORAGE',
    value: '${_gb(used)}/${_gb(total)} GB',
    sub: '${_gb(free)} GB FREE',
    color: _loadColor(fraction),
    fraction: fraction,
  );
}

// -------------------------------------------------------------------- tiles

class _Tile extends StatelessWidget {
  const _Tile({
    required this.label,
    required this.value,
    required this.color,
    this.sub,
    this.fraction,
    this.leading,
  });

  final String label;
  final String value;
  final String? sub;
  final Color color;
  final double? fraction;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final String? subText = sub;
    final double? bar = fraction;
    final Widget? lead = leading;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(label, style: JarvisText.label),
        const SizedBox(height: 3),
        Row(
          children: <Widget>[
            if (lead != null) ...<Widget>[lead, const SizedBox(width: 6)],
            Flexible(
              child: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: JarvisText.value.copyWith(color: color),
              ),
            ),
          ],
        ),
        if (subText != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              subText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: JarvisText.sub,
            ),
          ),
        if (bar != null)
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: SegmentBar(fraction: bar, color: color),
          ),
      ],
    );
  }
}

class _GpsStrip extends StatelessWidget {
  const _GpsStrip({required this.snapshot});

  final TelemetrySnapshot snapshot;

  static String _coord(double? value, String positive, String negative) {
    if (value == null) return '--.-----°';
    return '${value.abs().toStringAsFixed(5)}°${value >= 0 ? positive : negative}';
  }

  @override
  Widget build(BuildContext context) {
    final TelemetrySnapshot s = snapshot;

    final Color color = switch (s.gpsStatus) {
      GpsStatus.locked => JarvisColors.cyan,
      GpsStatus.initializing => JarvisColors.amber,
      GpsStatus.searching => JarvisColors.amber,
      GpsStatus.disabled => JarvisColors.alert,
      GpsStatus.denied => JarvisColors.alert,
    };

    final String accuracy =
        s.accuracy == null ? '' : ' ±${s.accuracy!.round()}m';
    final String status = switch (s.gpsStatus) {
      GpsStatus.locked => 'LOCKED$accuracy',
      GpsStatus.initializing => 'INIT',
      GpsStatus.searching => 'SEARCHING',
      GpsStatus.disabled => 'GPS OFF',
      GpsStatus.denied => 'NO PERMISSION',
    };

    final String altitude =
        s.altitude == null ? '--- m' : '${s.altitude!.round()} m';
    final String speed =
        s.speed == null ? '-.- km/h' : '${(s.speed! * 3.6).toStringAsFixed(1)} km/h';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Text('GEO-LOCATION', style: JarvisText.label),
            const Spacer(),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: color.fade(0.12),
                border: Border.all(color: color.fade(0.7)),
              ),
              child: Text(
                status,
                style: JarvisText.label.copyWith(color: color),
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _reading('LAT', _coord(s.latitude, 'N', 'S')),
                  const SizedBox(height: 2),
                  _reading('LON', _coord(s.longitude, 'E', 'W')),
                ],
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _reading('ALT', altitude),
                  const SizedBox(height: 2),
                  _reading('SPD', speed),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _reading(String key, String value) {
    return Text.rich(
      TextSpan(
        children: <InlineSpan>[
          TextSpan(text: '$key ', style: JarvisText.sub),
          TextSpan(text: value, style: JarvisText.reading),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

/// Segmented horizontal meter, 0..1.
class SegmentBar extends StatelessWidget {
  const SegmentBar({
    super.key,
    required this.fraction,
    required this.color,
    this.segments = 14,
  });

  final double fraction;
  final Color color;
  final int segments;

  @override
  Widget build(BuildContext context) {
    final double clamped = fraction < 0.0 ? 0.0 : (fraction > 1.0 ? 1.0 : fraction);
    final int filled = (clamped * segments).round();
    return SizedBox(
      height: 5,
      child: Row(
        children: <Widget>[
          for (int i = 0; i < segments; i++)
            Expanded(
              child: Container(
                margin: EdgeInsets.only(right: i == segments - 1 ? 0 : 2),
                color: i < filled ? color.fade(0.9) : color.fade(0.14),
              ),
            ),
        ],
      ),
    );
  }
}

/// Four ascending bars; [level] is 0..4, or -1 when unknown.
class SignalBars extends StatelessWidget {
  const SignalBars({super.key, required this.level, required this.color});

  final int level;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 20,
      height: 14,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          for (int i = 0; i < 4; i++)
            Container(
              width: 3,
              height: 4.0 + i * 3.3,
              margin: EdgeInsets.only(right: i == 3 ? 0 : 2),
              color: i < level ? color : color.fade(0.22),
            ),
        ],
      ),
    );
  }
}
