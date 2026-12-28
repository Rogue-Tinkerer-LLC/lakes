import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'format.dart';
import 'heading.dart';
import 'height.dart';
import 'lake.dart';
import 'level.dart';
import 'level_estimator.dart';
import 'location.dart';
import 'phone_height.dart';
import 'strings.dart' as strings;

// Provisional.
const maxFixAge = Duration(seconds: 15);
const worstAccuracyM = 100.0;

class DepthScreen extends StatefulWidget {
  const DepthScreen({
    super.key,
    required this.lake,
    required this.location,
    required this.compass,
    required this.savedLevel,
    required this.onLevelChanged,
    required this.phoneHeightFt,
    required this.onPhoneHeightChanged,
    this.now = DateTime.now,
  });

  final Lake lake;
  final Stream<LocationUpdate> location;
  final Stream<double> compass;

  /// The level kept from the last run.
  final SavedLevel? savedLevel;
  final ValueChanged<SavedLevel?> onLevelChanged;

  /// The phone's height above the water kept from the last run.
  final double phoneHeightFt;
  final ValueChanged<double> onPhoneHeightChanged;
  final DateTime Function() now;

  @override
  State<DepthScreen> createState() => _DepthScreenState();
}

class _DepthScreenState extends State<DepthScreen> {
  late final _estimator = LevelEstimator(widget.lake);
  late final TextEditingController _field;
  late final StreamSubscription<LocationUpdate> _location;
  late final StreamSubscription<double> _compass;
  late final Timer _tick;

  SavedLevel? _saved;
  String? _note;
  Fix? _fix;

  /// When the last fix came, kept after the fix itself is dropped.
  DateTime? _fixArrived;
  NoFixReason _noFixReason = NoFixReason.waiting;
  DateTime? _tooShallowSince;
  double? _compassDeg;
  late double _phoneHeightFt = widget.phoneHeightFt;

  @override
  void initState() {
    super.initState();
    _saved = widget.savedLevel;
    _field = TextEditingController(text: _fieldText(_saved));
    _location = widget.location.listen(_onLocation);
    // Many readings a second, so these wait for the next fix or tick to show.
    _compass = widget.compass.listen(
      (degrees) => _compassDeg = degrees,
      onError: (_) => _compassDeg = null,
    );
    // Keeps ages current and notices when fixes stop coming.
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
  }

  @override
  void dispose() {
    _tick.cancel();
    _compass.cancel();
    _location.cancel();
    _field.dispose();
    super.dispose();
  }

  void _onTick() {
    setState(() {
      final arrived = _fixArrived;
      if (_fix != null &&
          arrived != null &&
          widget.now().difference(arrived) > maxFixAge) {
        _dropFix(NoFixReason.waiting);
      }
    });
  }

  void _onLocation(LocationUpdate update) {
    setState(() {
      switch (update) {
        case NoFix(:final reason):
          _dropFix(reason);
        case GotFix(:final fix):
          _fix = fix;
          _fixArrived = widget.now();
          _estimator.add(fix, _phoneHeightFt);
          _tooShallowSince = tooShallowSince(
            _tooShallowSince,
            time: fix.time,
            speedMps: fix.speedMps,
            floorFt: widget.lake.floor.floorFt(fix.lat, fix.lon),
            levelFt: _level?.feet,
          );
      }
    });
  }

  void _dropFix(NoFixReason reason) {
    _fix = null;
    _tooShallowSince = null;
    _noFixReason = reason;
  }

  LevelEstimate? get _estimate => _estimator.estimate(_phoneHeightFt);

  LevelInUse? get _level => levelInUse(_saved, _estimate, widget.now());

  void _setLevel(SavedLevel? level, {String? note}) {
    FocusScope.of(context).unfocus();
    setState(() {
      _saved = level;
      _field.text = _fieldText(level);
      _note = note;
      _tooShallowSince = null;
    });
    widget.onLevelChanged(level);
  }

  void _setPhoneHeight(double feet) {
    setState(() => _phoneHeightFt = feet);
    widget.onPhoneHeightChanged(feet);
  }

  void _useTyped() {
    final lake = widget.lake;
    final feet = parseFeet(_field.text, lake.minLevelFt, lake.maxLevelFt);
    if (feet == null) {
      setState(
        () => _note = strings.levelOutOfRange(
          lake.minLevelFt.toStringAsFixed(1),
          lake.maxLevelFt.toStringAsFixed(1),
        ),
      );
      return;
    }
    _setLevel(SavedLevel(feet, LevelSource.typed, widget.now()));
  }

  void _setAtWatersEdge() {
    final fix = _fix;
    if (fix == null || _isPoor(fix)) {
      setState(() => _note = strings.detectNeedsGps);
      return;
    }
    final detected = detectLevel(widget.lake.floor, fix);
    if (detected == null) {
      setState(() => _note = strings.detectOffGrid);
      return;
    }
    if (detected.feet > widget.lake.maxLevelFt) {
      setState(() => _note = strings.detectTooHigh);
      return;
    }
    if (looksOverWater(detected.feet, _estimate)) {
      setState(() => _note = strings.overWater);
      return;
    }
    _setLevel(
      SavedLevel(detected.feet, LevelSource.detected, widget.now()),
      note: detected.spreadFt > steepBankFt
          ? strings.steepBank(detected.spreadFt.ceil())
          : null,
    );
  }

  void _setFromGps(double feet) {
    final lake = widget.lake;
    if (feet < lake.minLevelFt || feet > lake.maxLevelFt) {
      setState(() => _note = strings.gpsLevelOutOfRange(feet.round()));
      return;
    }
    _setLevel(SavedLevel(feet, LevelSource.gps, widget.now()));
  }

  @override
  Widget build(BuildContext context) {
    final fix = _fix;
    final level = _level;
    final estimate = _estimate;
    final lake = widget.lake;
    final heading = chooseHeading(
      speedMps: fix?.speedMps,
      courseDeg: fix?.courseDeg,
      compassDeg: _compassDeg,
    );
    final floorFt = fix == null || _isPoor(fix)
        ? null
        : lake.floor.floorFt(fix.lat, fix.lon);

    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(strings.appName, style: _titleStyle),
              const Text(strings.appSubtitle, style: _textStyle),
              const SizedBox(height: 16),
              ..._depthLines(fix, floorFt, level),
              const SizedBox(height: 16),
              const Text(strings.levelHeading, style: _headingStyle),
              _Line(_describeLevel(level, estimate)),
              const SizedBox(height: 8),
              TextField(
                controller: _field,
                style: _textStyle,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onSubmitted: (_) => _useTyped(),
                decoration: const InputDecoration(
                  labelText: strings.levelLabel,
                  border: OutlineInputBorder(),
                ),
              ),
              Wrap(
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: _useTyped,
                    child: const Text(strings.useLevel, style: _textStyle),
                  ),
                  TextButton(
                    onPressed: () => _setLevel(null),
                    child: const Text(strings.clearLevel, style: _textStyle),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: _setAtWatersEdge,
                    child: const Text(strings.setAtEdge, style: _textStyle),
                  ),
                  OutlinedButton(
                    onPressed: estimate == null
                        ? null
                        : () => _setFromGps(estimate.feet),
                    child: const Text(strings.setFromGps, style: _textStyle),
                  ),
                ],
              ),
              if (_note case final note?) _Line(note),
              const _Line(strings.edgeInstruction),
              if (estimate == null)
                _Line(switch (_estimator.timeLeft) {
                  null => strings.gpsNotStarted,
                  final left => strings.gpsNotReady(formatTimeLeft(left)),
                }),
              const SizedBox(height: 8),
              PhoneHeightField(
                feet: _phoneHeightFt,
                onChanged: _setPhoneHeight,
              ),
              const SizedBox(height: 16),
              if (fix?.speedMps case final speedMps?)
                _Line(strings.speed(wholeMph(speedMps))),
              if (heading != null)
                _Line(
                  (heading.fromCourse
                      ? strings.gpsHeading
                      : strings.compassHeading)(formatHeading(heading.degrees)),
                ),
              if (fix?.accuracyM case final accuracyM?)
                _Line(strings.gpsAccuracy((accuracyM * feetPerMetre).ceil())),
              if (fix != null)
                _Line(
                  strings.position(
                    fix.lat.toStringAsFixed(5),
                    fix.lon.toStringAsFixed(5),
                  ),
                ),
              if (floorFt != null)
                _Line(strings.floorHere(floorFt.toStringAsFixed(1))),
              const SizedBox(height: 16),
              const Text(strings.gpsCheckHeading, style: _headingStyle),
              _Line(
                estimate == null
                    ? strings.noGpsEstimate
                    : strings.gpsEstimate(
                        estimate.feet.floor(),
                        estimate.spreadFt.ceil(),
                        estimate.minutes,
                      ),
              ),
              _Line(_describeRawHeight(fix)),
            ],
          ),
        ),
      ),
      // Outside the scrolling part, so it is always in view.
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(strings.disclaimer, style: TextStyle(fontSize: 15)),
              const SizedBox(height: 4),
              const Text(
                strings.notAffiliated,
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              Text(
                strings.credit(lake.publisher, lake.surveyYear, lake.license),
                style: const TextStyle(fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _depthLines(Fix? fix, double? floorFt, LevelInUse? level) {
    if (fix == null) {
      return [
        _Message(switch (_noFixReason) {
          NoFixReason.waiting => switch (_fixArrived) {
            null => strings.waitingForGps,
            final arrived => strings.lostGps(
              formatFixAge(widget.now().difference(arrived)),
            ),
          },
          NoFixReason.locationOff => strings.locationOff,
          NoFixReason.permissionDenied => strings.permissionDenied,
          NoFixReason.approximateOnly => strings.approximateOnly,
        }),
      ];
    }
    if (fix.accuracyM case final accuracyM? when _isPoor(fix)) {
      return [
        _Message(strings.poorAccuracy((accuracyM * feetPerMetre).ceil())),
      ];
    }
    if (levelLooksTooLow(_tooShallowSince, fix.time)) {
      return const [_Message(strings.levelTooLow)];
    }
    final depth = depthOver(floorFt, level?.feet);
    if (depth == null) return const [_Message(strings.needsLevel)];
    if (depth is NoReading) return const [_Message(strings.noReading)];
    final nearby = widget.lake.floor.floorRangeFt(
      fix.lat,
      fix.lon,
      fix.nearbyRadiusM,
    );
    final radiusFt = (fix.nearbyRadiusM * feetPerMetre).round();
    final shallowest = depthOver(nearby?.max, level?.feet);
    return [
      _BigText(_describeDepth(depth)),
      if (shallowest != null)
        _Line(strings.shallowest(radiusFt, _describeDepth(shallowest))),
      if (fix.accuracyM case final accuracyM? when accuracyM > maxNearbyRadiusM)
        _Line(
          strings.wideAccuracy((accuracyM * feetPerMetre).ceil(), radiusFt),
        ),
    ];
  }

  String _describeLevel(LevelInUse? level, LevelEstimate? estimate) {
    if (level == null) {
      final saved = _saved;
      if (saved == null) return strings.noLevel;
      return strings.staleLevel(
        _levelFeet(saved.feet, saved.source),
        formatAge(widget.now().difference(saved.setAt)),
      );
    }
    final feet = _levelFeet(level.feet, level.source);
    final age = formatAge(level.age ?? Duration.zero);
    return switch (level.source) {
      LevelSource.typed => strings.typedLevel(feet, age),
      LevelSource.detected => strings.detectedLevel(feet, age),
      LevelSource.gps when level.age != null => strings.setGpsLevel(feet, age),
      LevelSource.gps => strings.gpsLevel(
        estimate!.feet.floor(),
        estimate.spreadFt.ceil(),
        estimate.minutes,
      ),
    };
  }
}

/// A GPS level is too rough for tenths. It rounds down, since a level that is
/// too high reads too deep.
String _levelFeet(double feet, LevelSource source) =>
    source == LevelSource.gps ? '${feet.floor()}' : feet.toStringAsFixed(1);

String _fieldText(SavedLevel? level) =>
    level == null ? '' : _levelFeet(level.feet, level.source);

bool _isPoor(Fix fix) => (fix.accuracyM ?? 0) > worstAccuracyM;

String _describeRawHeight(Fix? fix) {
  final height = fix?.height;
  if (height == null) return strings.noRawHeight;
  final accuracyM = fix?.heightAccuracyM;
  return switch (height.kind) {
    HeightKind.ellipsoidal => strings.rawEllipsoidal,
    HeightKind.meanSeaLevel => strings.rawMeanSeaLevel,
  }(
    height.metres.toStringAsFixed(1),
    accuracyM == null
        ? strings.noVerticalAccuracy
        : strings.verticalAccuracy(accuracyM.toStringAsFixed(1)),
  );
}

String _describeDepth(Depth depth) => switch (depth) {
  NoReading() => strings.noReading,
  DryOrVeryShallow() => strings.dryOrVeryShallow,
  DepthFeet(feet: 0) => strings.underOneFoot,
  DepthFeet(:final feet) => strings.feet(feet),
};

const _titleStyle = TextStyle(fontSize: 28, fontWeight: FontWeight.bold);
const _headingStyle = TextStyle(fontSize: 20, fontWeight: FontWeight.bold);
const _textStyle = TextStyle(fontSize: 18);

class _Line extends StatelessWidget {
  const _Line(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Text(text, style: _textStyle),
  );
}

class _Message extends StatelessWidget {
  const _Message(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
  );
}

/// One line as large as the screen's width allows.
class _BigText extends StatelessWidget {
  const _BigText(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: Alignment.centerLeft,
    child: Text(
      text,
      style: const TextStyle(fontSize: 112, fontWeight: FontWeight.bold),
    ),
  );
}
