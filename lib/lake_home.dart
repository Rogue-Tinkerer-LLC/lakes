import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'depth_screen.dart';
import 'keep_screen_on.dart';
import 'lake.dart';
import 'level.dart';
import 'level_store.dart';
import 'location.dart';
import 'map_painter.dart';
import 'map_view.dart';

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
    required this.fetchGaugeLevel,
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
  final Future<SavedLevel?> Function(
    Lake lake, {
    required Future<bool> Function() inView,
  })
  fetchGaugeLevel;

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

  /// The last time each lake's gauge was asked, by the lake's id. Kept here
  /// since the limit on asking outlasts a lake's screen.
  final _gaugeAsks = <String, GaugeAsk>{};

  /// The last level saved from each lake's gauge in this run, by the lake's id.
  final _gaugeLevels = <String, SavedLevel>{};

  /// Ends when the open lake makes way for another, or for good.
  var _closed = Completer<void>();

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
    setState(() => _opened = opened);
    unawaited(saveLastLake(id));
  }

  /// The last lake goes at once, so that nothing of it shows for this one and
  /// the two grids are never both in memory.
  void _switchTo(String id) {
    if (id == _id) return;
    _releasePainter();
    _closed.complete();
    _closed = Completer();
    setState(() => _opened = null);
    unawaited(_open(id));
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
      savedGaugeLevel: opened.savedGaugeLevel,
      gaugeAsk: _gaugeAsks[lake.id],
      fetchGaugeLevel: () {
        final closed = _closed.future;
        final answer = widget.fetchGaugeLevel(
          lake,
          inView: () async {
            final shown = await inView(closed: closed);
            // Cut short, so it does not count toward the limit.
            if (!shown) _gaugeAsks.remove(lake.id);
            return shown;
          },
        );
        _gaugeAsks[lake.id] = (at: widget.now(), answer: answer);
        return answer;
      },
      onGaugeLevelChanged: (level) {
        // A closed screen does not know what a later one of its lake got.
        final saved = _gaugeLevels[lake.id];
        if (saved != null &&
            saved.isFresh(widget.now(), lake.maxLevelAge) &&
            saved.setAt.isAfter(level.setAt)) {
          return;
        }
        _gaugeLevels[lake.id] = level;
        unawaited(saveGaugeLevel(lake.id, level));
      },
      keepScreenOn: widget.keepScreenOn,
      now: widget.now,
    );
  }
}
