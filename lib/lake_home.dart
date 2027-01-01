import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'depth_screen.dart';
import 'gauge.dart';
import 'keep_screen_on.dart';
import 'lake.dart';
import 'level.dart';
import 'level_store.dart';
import 'location.dart';
import 'map_painter.dart';
import 'map_view.dart';

/// How long to wait before asking the server again, when it did not say.
const gaugeInterval = Duration(minutes: 5);

/// A lake with its grid, and the levels kept from the last time it was open.
typedef OpenedLake = ({
  Lake lake,
  SavedLevel? savedLevel,
  SavedLevel? savedGaugeLevel,
});

/// Shows one of the [lakes] at a time: the [first], then whichever the user
/// picks or the phone arrives on. Only that one's grid is in memory.
class LakeHome extends StatefulWidget {
  const LakeHome({
    super.key,
    required this.lakes,
    required this.first,
    required this.openLake,
    required this.location,
    required this.compass,
    required this.fetchGaugeLevels,
    required this.keepScreenOn,
    this.now = DateTime.now,
  });

  final List<LakeInfo> lakes;

  /// The id of the lake to start with. Not the lake itself, whose grid would
  /// then stay in memory for as long as this widget does.
  final String first;
  final Future<OpenedLake> Function(String id) openLake;
  final Stream<LocationUpdate> location;

  /// Listened to again for each lake.
  final Stream<double> compass;
  final Future<GaugeAnswers?> Function(List<LakeInfo> lakes) fetchGaugeLevels;

  /// For the menu, and disposed of with this widget.
  final KeepScreenOn keepScreenOn;
  final DateTime Function() now;

  @override
  State<LakeHome> createState() => _LakeHomeState();
}

class _LakeHomeState extends State<LakeHome> {
  late String _id;

  /// Null while the lake is on its way.
  OpenedLake? _opened;

  /// The lake the phone was on last, by its position. Null on none of them.
  String? _phoneOn;

  /// When the last good position came. Null until one has.
  DateTime? _locatedAt;

  /// The time of that position, by its own account.
  DateTime? _fixTime;

  /// Whether the user has picked a map.
  bool _picked = false;

  /// The last level the server gave, by the lake's id, for each lake that has
  /// been open or in an answer. Its times are by the server's clock. Null for a
  /// lake it has none for now.
  final _gaugeLevels = <String, SavedLevel?>{};

  /// How far the phone's clock is behind the server's. Unknown until the first
  /// answer of the run, and the phone's clock is trusted until then.
  Duration _clockBehind = Duration.zero;

  /// How long the server need not be asked about a lake, and since when, by the
  /// lake's id. A lake it has not been asked about has none.
  final _gaugeWaits = <String, ({DateTime from, Duration wait})>{};

  /// The request that is under way, for whichever lakes open meanwhile.
  Future<void>? _asking;

  final _closed = Completer<void>();

  /// Shared, since each lake's screen listens anew.
  late final Stream<LocationUpdate> _location;
  late final StreamSubscription<LocationUpdate> _arrivals;

  /// Why there is no position, for a screen that comes between two updates.
  /// The next one can be long in coming, or never come.
  NoFix? _noFix;

  @override
  void initState() {
    super.initState();
    _open(widget.first);
    _location = widget.location.asBroadcastStream(
      onCancel: (location) => location.cancel(),
    );
    _arrivals = _location.listen(_onLocation);
  }

  @override
  void dispose() {
    _arrivals.cancel();
    _closed.complete();
    widget.keepScreenOn.dispose();
    _releasePainter();
    super.dispose();
  }

  void _releasePainter() {
    if (_opened case final opened?) MapPainter.release(opened.lake.floor);
  }

  Future<void> _open(String id) async {
    _id = id;
    final opened = await widget.openLake(id);
    // Another lake may have been asked for since, and then this one again.
    if (!mounted || _id != id || _opened != null) return;
    // An answer that came while it loaded counts, even one without a level.
    _gaugeLevels.putIfAbsent(id, () => opened.savedGaugeLevel);
    setState(() => _opened = opened);
    unawaited(saveLastLake(id));
  }

  /// The last lake goes at once, so that nothing of it shows for this one and
  /// the two grids are never both in memory.
  void _switchTo(String id) {
    if (id == _id) return;
    _releasePainter();
    setState(() => _opened = null);
    unawaited(_open(id));
  }

  /// The last level the server gave for a lake, once it has been asked if that
  /// is due.
  Future<SavedLevel?> _gaugeLevel(String id) async {
    final lake = widget.lakes.firstWhere((lake) => lake.id == id);
    if (_gaugeIsDue(lake, widget.now())) {
      _asking ??= _askGauges().whenComplete(() => _asking = null);
    }
    await _asking;
    return _gaugeByPhone(id);
  }

  SavedLevel? _gaugeByPhone(String id) =>
      _gaugeLevels[id]?.byClock(_clockBehind);

  bool _gaugeIsDue(LakeInfo lake, DateTime now) {
    final waiting = _gaugeWaits[lake.id];
    if (waiting == null) return true;
    final (:from, :wait) = waiting;
    final waited = now.difference(from);
    // Either way, since the clock can be set back.
    if (waited.abs() >= wait) return true;
    // A wait from a failure, or by a clock that is ahead, can outlast the
    // level. Its end counts once, or a server that fails would be asked on and
    // on.
    final end = _gaugeByPhone(lake.id)?.endsAt(lake.maxLevelAge);
    return end != null &&
        !end.isBefore(from) &&
        now.isAfter(end) &&
        waited >= shortestWait;
  }

  Future<void> _askGauges() async {
    // The state has no widget once the app has closed.
    final home = widget;
    if (await inView(closed: _closed.future)) {
      GaugeAnswers? answers;
      try {
        answers = await home.fetchGaugeLevels(home.lakes);
      } on Object catch (e) {
        // An Error too, which then waits as any other failure does.
        debugPrint('No levels: $e');
      }
      final now = home.now();
      if (answers != null) _clockBehind = answers.behind;
      for (final lake in home.lakes) {
        final id = lake.id;
        final wait = answers?.lakes[id]?.wait;
        // A failure takes back no wait that the server gave before.
        if (wait != null || _gaugeIsDue(lake, now)) {
          _gaugeWaits[id] = (from: now, wait: wait ?? gaugeInterval);
        }
        // Every lake's, for when there is no signal at the next one. None is
        // saved too: the server may have taken its level back, which is then
        // too high, and no error code or lack of one rules that out.
        if (answers?.lakes[id] case (:final level, wait: _)) {
          _gaugeLevels[id] = level;
          unawaited(saveGaugeLevel(id, level));
        }
      }
    }
  }

  void _pick(String id) {
    _picked = true;
    _switchTo(id);
  }

  void _onLocation(LocationUpdate update) {
    switch (update) {
      case NoFix():
        _noFix = update;
      case GotFix(:final fix):
        // Not the position itself, which a new screen would take for a current
        // one.
        _noFix = const NoFix(NoFixReason.waiting);
        if (isPoor(fix)) return;
        // A delayed one says nothing of where the phone is now. Only for a
        // while, since the clock can be set back.
        final at = _locatedAt;
        if (at != null &&
            widget.now().difference(at).abs() <= maxFixAge &&
            (_fixTime?.isAfter(fix.time) ?? false)) {
          return;
        }
        // Leaving takes more than arriving. A position can be this far off, so
        // at the edge the phone would seem to leave and come back.
        final on = widget.lakes
            .where(
              (lake) =>
                  pointOnGrid(
                    lake.area,
                    fix.lat,
                    fix.lon,
                    marginM: lake.id == _phoneOn ? worstAccuracyM : 0,
                  ) !=
                  null,
            )
            .firstOrNull
            ?.id;
        // A first position that comes after a pick is no arrival. The phone may
        // have been there all along.
        final arrived = _locatedAt != null || !_picked;
        _locatedAt = widget.now();
        _fixTime = fix.time;
        // Only on arrival, so that a map picked from the menu stays.
        if (on == _phoneOn) return;
        _phoneOn = on;
        if (on != null && arrived) _switchTo(on);
    }
  }

  /// Whether a position is likely to come soon. At the start one may, and after
  /// that only while they keep coming.
  bool get _expectsPosition {
    final at = _locatedAt;
    return !_picked ||
        at != null && widget.now().difference(at).abs() <= maxFixAge;
  }

  /// The updates from now on, after [_noFix].
  Stream<LocationUpdate> _locationFromNow() => Stream.multi((screen) {
    if (_noFix case final noFix?) screen.add(noFix);
    unawaited(screen.addStream(_location));
  });

  @override
  Widget build(BuildContext context) {
    final opened = _opened;
    if (opened == null) {
      final lake = widget.lakes.firstWhere((lake) => lake.id == _id);
      return Scaffold(appBar: AppBar(title: LakeTitle(lake.name)));
    }
    final lake = opened.lake;
    return DepthScreen(
      // A state of its own for each lake.
      key: ValueKey(lake.id),
      lake: lake,
      lakes: widget.lakes,
      onOpenLake: _pick,
      location: _locationFromNow(),
      awaitsBoat: _expectsPosition,
      compass: widget.compass,
      savedLevel: opened.savedLevel,
      onLevelChanged: (level) => saveLevel(lake.id, level),
      savedGaugeLevel: _gaugeByPhone(lake.id),
      fetchGaugeLevel: () => _gaugeLevel(lake.id),
      keepScreenOn: widget.keepScreenOn,
      now: widget.now,
    );
  }
}
