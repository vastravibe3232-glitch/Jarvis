import 'dart:async';

import 'package:battery_plus/battery_plus.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';

import '../core/haptics.dart';
import '../core/jarvis_signals.dart';

enum GpsStatus { initializing, searching, locked, disabled, denied }

enum LinkType { offline, wifi, cellular, ethernet, vpn, other }

/// Immutable view of everything the telemetry header displays.
@immutable
class TelemetrySnapshot {
  TelemetrySnapshot({
    this.batteryPercent,
    this.batteryState = BatteryState.unknown,
    this.link = LinkType.offline,
    this.signalLevel = -1,
    this.rssiDbm,
    this.gpsStatus = GpsStatus.initializing,
    this.latitude,
    this.longitude,
    this.altitude,
    this.accuracy,
    this.speed,
    this.ramTotalMb,
    this.ramAvailMb,
    this.storageTotalMb,
    this.storageFreeMb,
    DateTime? updatedAt,
  }) : updatedAt = updatedAt ?? DateTime.now();

  final int? batteryPercent;
  final BatteryState batteryState;

  final LinkType link;

  /// 0..4 bars, or -1 when the platform cannot report it.
  final int signalLevel;
  final int? rssiDbm;

  final GpsStatus gpsStatus;
  final double? latitude;
  final double? longitude;
  final double? altitude;
  final double? accuracy;

  /// Metres per second.
  final double? speed;

  final int? ramTotalMb;
  final int? ramAvailMb;
  final int? storageTotalMb;
  final int? storageFreeMb;

  final DateTime updatedAt;

  bool get isCharging =>
      batteryState == BatteryState.charging || batteryState == BatteryState.full;

  String get chargingLabel => switch (batteryState) {
        BatteryState.charging => 'CHARGING',
        BatteryState.full => 'FULLY CHARGED',
        BatteryState.discharging => 'ON BATTERY',
        BatteryState.connectedNotCharging => 'PLUGGED IN',
        BatteryState.unknown => 'POWER UNKNOWN',
      };

  String get linkLabel => switch (link) {
        LinkType.offline => 'OFFLINE',
        LinkType.wifi => 'WI-FI',
        LinkType.cellular => 'CELLULAR',
        LinkType.ethernet => 'ETHERNET',
        LinkType.vpn => 'VPN',
        LinkType.other => 'LINKED',
      };

  /// One-line summary handed to the language model as live device context.
  /// Coordinates are rounded to roughly 100 m before leaving the phone.
  String describe() {
    String gb(int mb) => (mb / 1024).toStringAsFixed(1);

    final List<String> parts = <String>[];

    final int? pct = batteryPercent;
    parts.add(pct == null
        ? 'battery unknown'
        : 'battery $pct% (${chargingLabel.toLowerCase()})');

    parts.add(link == LinkType.offline
        ? 'no network connection'
        : 'network ${linkLabel.toLowerCase()}${rssiDbm == null ? '' : ' $rssiDbm dBm'}');

    final double? lat = latitude;
    final double? lon = longitude;
    if (gpsStatus == GpsStatus.locked && lat != null && lon != null) {
      final String alt = altitude == null ? '' : ', altitude ${altitude!.round()} m';
      parts.add('approximate location ${lat.toStringAsFixed(3)}, ${lon.toStringAsFixed(3)}$alt');
    } else {
      parts.add('location unavailable');
    }

    final int? ramTotal = ramTotalMb;
    final int? ramFree = ramAvailMb;
    if (ramTotal != null && ramFree != null && ramTotal > 0) {
      parts.add('memory ${gb(ramTotal - ramFree)} of ${gb(ramTotal)} GB in use');
    }

    final int? diskTotal = storageTotalMb;
    final int? diskFree = storageFreeMb;
    if (diskTotal != null && diskFree != null && diskTotal > 0) {
      parts.add('storage ${gb(diskFree)} GB free');
    }

    return parts.join('; ');
  }
}

/// Streams live device telemetry: battery, network, GPS, RAM and storage.
class TelemetryService extends ChangeNotifier {
  TelemetryService(this._signals);

  static const MethodChannel _channel = MethodChannel('com.jarvis.hud/system');

  final JarvisSignals _signals;
  final Battery _battery = Battery();
  final Connectivity _connectivity = Connectivity();

  StreamSubscription<BatteryState>? _batterySub;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;
  StreamSubscription<Position>? _gpsSub;
  Timer? _pollTimer;

  bool _started = false;
  bool _disposed = false;
  bool _gpsStarting = false;
  bool _linkKnown = false;
  bool _lowBatteryWarned = false;
  int _tick = 0;

  int? _batteryPercent;
  BatteryState _batteryState = BatteryState.unknown;
  LinkType _link = LinkType.offline;
  int _signalLevel = -1;
  int? _rssi;
  GpsStatus _gpsStatus = GpsStatus.initializing;
  double? _lat;
  double? _lon;
  double? _alt;
  double? _acc;
  double? _speed;
  int? _ramTotal;
  int? _ramAvail;
  int? _storageTotal;
  int? _storageFree;

  TelemetrySnapshot _snapshot = TelemetrySnapshot();

  TelemetrySnapshot get snapshot => _snapshot;

  Future<void> start() async {
    if (_started || _disposed) return;
    _started = true;

    _signals.log(LogSource.system, 'TELEMETRY BUS INITIALISING');

    await Future.wait<void>(<Future<void>>[_pollBattery(), _pollDiagnostics()]);

    _batterySub = _battery.onBatteryStateChanged.listen(
      (BatteryState state) {
        _batteryState = state;
        unawaited(_pollBattery());
      },
      onError: (Object _) {},
    );

    _connectivitySub = _connectivity.onConnectivityChanged.listen(
      (List<ConnectivityResult> _) => unawaited(_pollDiagnostics()),
      onError: (Object _) {},
    );

    _pollTimer = Timer.periodic(const Duration(seconds: 5), (Timer _) {
      _tick++;
      unawaited(_pollDiagnostics());
      if (_tick % 3 == 0) {
        unawaited(_pollBattery());
      }
    });

    _signals.log(LogSource.system, 'TELEMETRY ONLINE');
    unawaited(_startGps());
  }

  /// Forces an immediate refresh of every sensor. Also retries GPS if it was off or denied.
  Future<void> refreshNow() async {
    if (_disposed) return;
    await Future.wait<void>(<Future<void>>[_pollBattery(), _pollDiagnostics()]);
    if (_gpsSub == null &&
        (_gpsStatus == GpsStatus.disabled || _gpsStatus == GpsStatus.denied)) {
      unawaited(_startGps());
    }
  }

  // ---------------------------------------------------------------- battery

  Future<void> _pollBattery() async {
    try {
      _batteryPercent = await _battery.batteryLevel;
      _batteryState = await _battery.batteryState;
    } catch (_) {
      // Leave previous values in place.
    }

    final int? pct = _batteryPercent;
    if (pct != null) {
      if (pct <= 15 && !(_batteryState == BatteryState.charging)) {
        if (!_lowBatteryWarned) {
          _lowBatteryWarned = true;
          _signals.log(LogSource.warning, 'POWER CELL CRITICAL: $pct%');
          Haptics.alert();
        }
      } else if (pct > 20 || _batteryState == BatteryState.charging) {
        _lowBatteryWarned = false;
      }
    }
    _publish();
  }

  // ------------------------------------------------- network, RAM, storage

  Future<void> _pollDiagnostics() async {
    final LinkType previousLink = _link;

    try {
      final Map<String, dynamic>? raw =
          await _channel.invokeMapMethod<String, dynamic>('getDiagnostics');
      if (raw != null) {
        _ramTotal = _asInt(raw['ramTotalMb']);
        _ramAvail = _asInt(raw['ramAvailMb']);
        _storageTotal = _asInt(raw['storageTotalMb']);
        _storageFree = _asInt(raw['storageFreeMb']);
        _link = _linkFromNative(raw['linkType'] as String?);
        _signalLevel = _asInt(raw['signalLevel']) ?? -1;
        _rssi = _asInt(raw['rssiDbm']);
      }
    } catch (_) {
      try {
        final List<ConnectivityResult> results =
            await _connectivity.checkConnectivity();
        _link = _linkFromConnectivity(results);
        _signalLevel = -1;
        _rssi = null;
      } catch (_) {
        // Keep the last known values.
      }
    }

    if (_linkKnown && previousLink != _link) {
      _signals.log(
        _link == LinkType.offline ? LogSource.warning : LogSource.system,
        'UPLINK: ${_publishLabel(_link)}',
      );
    }
    _linkKnown = true;
    _publish();
  }

  static String _publishLabel(LinkType type) => switch (type) {
        LinkType.offline => 'CARRIER LOST',
        LinkType.wifi => 'WI-FI ESTABLISHED',
        LinkType.cellular => 'CELLULAR ESTABLISHED',
        LinkType.ethernet => 'ETHERNET ESTABLISHED',
        LinkType.vpn => 'VPN TUNNEL ACTIVE',
        LinkType.other => 'LINK ESTABLISHED',
      };

  static int? _asInt(Object? value) => value is num ? value.toInt() : null;

  static LinkType _linkFromNative(String? value) => switch (value) {
        'WIFI' => LinkType.wifi,
        'CELL' => LinkType.cellular,
        'ETHERNET' => LinkType.ethernet,
        'VPN' => LinkType.vpn,
        'OTHER' => LinkType.other,
        _ => LinkType.offline,
      };

  static LinkType _linkFromConnectivity(List<ConnectivityResult> results) {
    if (results.contains(ConnectivityResult.wifi)) return LinkType.wifi;
    if (results.contains(ConnectivityResult.mobile)) return LinkType.cellular;
    if (results.contains(ConnectivityResult.ethernet)) return LinkType.ethernet;
    if (results.contains(ConnectivityResult.vpn)) return LinkType.vpn;
    if (results.isEmpty || results.contains(ConnectivityResult.none)) {
      return LinkType.offline;
    }
    return LinkType.other;
  }

  // -------------------------------------------------------------------- gps

  Future<void> _startGps() async {
    if (_gpsStarting || _gpsSub != null || _disposed) return;
    _gpsStarting = true;
    try {
      final bool serviceOn = await Geolocator.isLocationServiceEnabled();
      if (!serviceOn) {
        _gpsStatus = GpsStatus.disabled;
        _signals.log(LogSource.warning, 'GPS: LOCATION SERVICE DISABLED');
        _publish();
        return;
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        _gpsStatus = GpsStatus.denied;
        _signals.log(LogSource.warning, 'GPS: PERMISSION DENIED');
        _publish();
        return;
      }

      _gpsStatus = GpsStatus.searching;
      _signals.log(LogSource.system, 'GPS: ACQUIRING SATELLITES');
      _publish();

      const LocationSettings settings = LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 3,
      );
      _gpsSub = Geolocator.getPositionStream(locationSettings: settings).listen(
        _onPosition,
        onError: (Object _) {
          _gpsStatus = GpsStatus.searching;
          _publish();
        },
      );

      final Position? lastKnown = await Geolocator.getLastKnownPosition();
      if (lastKnown != null && _lat == null) {
        _onPosition(lastKnown);
      }
    } catch (_) {
      _gpsStatus = GpsStatus.searching;
      _publish();
    } finally {
      _gpsStarting = false;
    }
  }

  void _onPosition(Position position) {
    final bool firstFix = _gpsStatus != GpsStatus.locked;
    _lat = position.latitude;
    _lon = position.longitude;
    _alt = position.altitude;
    _acc = position.accuracy;
    _speed = position.speed;
    _gpsStatus = GpsStatus.locked;
    if (firstFix) {
      _signals.log(LogSource.system, 'GPS: LOCK ACQUIRED');
    }
    _publish();
  }

  // ---------------------------------------------------------------- publish

  void _publish() {
    if (_disposed) return;
    _snapshot = TelemetrySnapshot(
      batteryPercent: _batteryPercent,
      batteryState: _batteryState,
      link: _link,
      signalLevel: _signalLevel,
      rssiDbm: _rssi,
      gpsStatus: _gpsStatus,
      latitude: _lat,
      longitude: _lon,
      altitude: _alt,
      accuracy: _acc,
      speed: _speed,
      ramTotalMb: _ramTotal,
      ramAvailMb: _ramAvail,
      storageTotalMb: _storageTotal,
      storageFreeMb: _storageFree,
    );
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _pollTimer?.cancel();
    _batterySub?.cancel();
    _connectivitySub?.cancel();
    _gpsSub?.cancel();
    super.dispose();
  }
}
