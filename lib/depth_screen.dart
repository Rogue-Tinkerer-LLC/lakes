import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'about_page.dart';
import 'format.dart';
import 'heading.dart';
import 'height.dart';
import 'info_button.dart';
import 'lake.dart';
import 'level.dart';
import 'level_estimator.dart';
import 'location.dart';
import 'menu_drawer.dart';
import 'settings_page.dart';
import 'strings.dart' as strings;

// Provisional.
const maxFixAge = Duration(seconds: 15);
const worstAccuracyM = 100.0;
const typingPause = Duration(milliseconds: 600);

const gaugeInterval = Duration(minutes: 5);

class DepthScreen extends StatefulWidget {
  const DepthScreen({
    super.key,
    required this.lake,
    required this.location,
    required this.compass,
    required this.savedLevel,
    required this.onLevelChanged,
    required this.savedGaugeLevel,
    required this.fetchGaugeLevel,
    required this.onGaugeLevelChanged,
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

  /// The last level the lake gauge gave.
  final SavedLevel? savedGaugeLevel;

  /// Looks up the level now, or gives null when it cannot.
  final Future<SavedLevel?> Function() fetchGaugeLevel;
  final ValueChanged<SavedLevel> onGaugeLevelChanged;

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
  final _fieldFocus = FocusNode();
  late final StreamSubscription<LocationUpdate> _location;
  late final StreamSubscription<double> _compass;
  late final Timer _tick;
  late final AppLifecycleListener _lifecycle;

  /// Runs while the field holds typing that is not in use yet.
  Timer? _typing;

  SavedLevel? _saved;
  late SavedLevel? _gauge = widget.savedGaugeLevel;
  DateTime? _gaugeAsked;

  /// Whether the last lookup failed. One still running has not.
  bool _gaugeFailed = false;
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
    _fieldFocus.addListener(_onFieldFocus);
    _dropOldText();
    _location = widget.location.listen(_onLocation);
    // Many readings a second, so these wait for the next fix or tick to show.
    _compass = widget.compass.listen(
      (degrees) => _compassDeg = degrees,
      onError: (_) => _compassDeg = null,
    );
    // Keeps ages current and notices when fixes stop coming.
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
    _lifecycle = AppLifecycleListener(onResume: _askGauge);
    unawaited(_askGauge());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _tick.cancel();
    _typing?.cancel();
    _compass.cancel();
    _location.cancel();
    _field.dispose();
    _fieldFocus.dispose();
    super.dispose();
  }

  Future<void> _askGauge() async {
    final asked = _gaugeAsked;
    if (asked != null && widget.now().difference(asked) < gaugeInterval) return;
    _gaugeAsked = widget.now();
    final level = await widget.fetchGaugeLevel();
    if (!mounted) return;
    setState(() {
      _gaugeFailed = level == null;
      if (level == null) return;
      _gauge = level;
      // With nothing entered, a note is about the button that now goes away.
      if (_field.text.isEmpty) _note = null;
    });
    if (level != null) widget.onGaugeLevelChanged(level);
  }

  void _onTick() {
    setState(() {
      final arrived = _fixArrived;
      if (_fix != null &&
          arrived != null &&
          widget.now().difference(arrived) > maxFixAge) {
        _dropFix(NoFixReason.waiting);
      }
      _dropOldText();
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

  /// The gauge level while it is good to use.
  SavedLevel? get _freshGauge =>
      (_gauge?.isFresh(widget.now()) ?? false) ? _gauge : null;

  LevelInUse? get _level =>
      levelInUse(_saved, _estimate, widget.now(), gauge: _gauge);

  bool get _isTyping => _typing?.isActive ?? false;

  void _useLevel(SavedLevel? level, {String? note}) {
    setState(() {
      _saved = level;
      _note = note;
      _tooShallowSince = null;
    });
    widget.onLevelChanged(level);
  }

  /// Uses a level that the button worked out, and shows it.
  void _setLevel(SavedLevel level, {String? note}) {
    _typing?.cancel();
    _fieldFocus.unfocus();
    _field.text = _fieldText(level);
    _useLevel(level, note: note);
  }

  void _clearLevel() {
    _typing?.cancel();
    _field.clear();
    _useLevel(null);
  }

  /// The field only ever shows a level in use, so one past its life goes.
  void _dropOldText() {
    final saved = _saved;
    if (saved != null &&
        !saved.isFresh(widget.now()) &&
        !_isTyping &&
        _field.text.isNotEmpty) {
      _field.clear();
    }
  }

  void _setPhoneHeight(double feet) {
    setState(() => _phoneHeightFt = feet);
    widget.onPhoneHeightChanged(feet);
  }

  /// Waits for a pause, so that half a number is not taken for a bad one.
  void _onTyped(String _) {
    _typing?.cancel();
    setState(() => _typing = Timer(typingPause, _useTyped));
  }

  void _onFieldFocus() {
    if (!_fieldFocus.hasFocus) _finishTyping();
  }

  /// Leaves the level alone when nothing was typed, so its age and source stay.
  void _finishTyping() {
    if (_isTyping) _useTyped();
  }

  void _useTyped() {
    _typing?.cancel();
    if (_field.text.trim().isEmpty) {
      _useLevel(null);
      return;
    }
    final lake = widget.lake;
    final feet = parseFeet(_field.text, lake.minLevelFt, lake.maxLevelFt);
    if (feet == null) {
      _useLevel(
        null,
        note: strings.levelOutOfRange(
          lake.minLevelFt.toStringAsFixed(1),
          lake.maxLevelFt.toStringAsFixed(1),
        ),
      );
      return;
    }
    _useLevel(SavedLevel(feet, LevelSource.typed, widget.now()));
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

  @override
  Widget build(BuildContext context) {
    final fix = _fix;
    final level = _level;
    final estimate = _estimate;
    final lake = widget.lake;
    final gauge = _freshGauge;
    final onGauge = gauge != null && !_gaugeFailed;
    final hasText = _field.text.isNotEmpty;
    final heading = chooseHeading(
      speedMps: fix?.speedMps,
      courseDeg: fix?.courseDeg,
      compassDeg: _compassDeg,
    );
    final floorFt = fix == null || _isPoor(fix)
        ? null
        : lake.floor.floorFt(fix.lat, fix.lon);

    return Scaffold(
      appBar: AppBar(title: const Text(strings.mainTitle)),
      drawer: MenuDrawer(
        settings: (_) => SettingsPage(
          phoneHeightFt: _phoneHeightFt,
          onPhoneHeightChanged: _setPhoneHeight,
        ),
        about: (_) => AboutPage(lake: widget.lake),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // A minimum, so that the rows below stay put as this changes.
              ConstrainedBox(
                constraints: BoxConstraints(
                  // A depth and its Shallow row. The rare accuracy warning
                  // moves the rows, rather than leave a gap for it always.
                  minHeight:
                      MediaQuery.textScalerOf(context).scale(_bigSize) *
                          _bigHeight +
                      kMinInteractiveDimension +
                      8,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: _depthLines(fix, floorFt, level),
                ),
              ),
              const Divider(height: 24),
              LabeledRow(
                label: strings.levelLabel,
                info: strings.levelInfo,
                child: Semantics(
                  container: true,
                  label: strings.levelLabel,
                  child: TextField(
                    controller: _field,
                    focusNode: _fieldFocus,
                    style: _valueStyle,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onChanged: _onTyped,
                    onSubmitted: (_) => _finishTyping(),
                    // The iPhone's number pad has no key that closes it.
                    // Not the scope's unfocus, which remembers the field and
                    // hands it back when a dialog or page closes.
                    onTapOutside: (_) => _fieldFocus.unfocus(),
                    decoration: InputDecoration(
                      border: const OutlineInputBorder(),
                      isDense: true,
                      hintText: gauge != null
                          ? _feetText(gauge)
                          : estimate == null
                          ? strings.noGpsLevel
                          : formatGpsLevel(estimate.feet),
                      // Not suffixText, which hides itself and moves.
                      suffixIcon: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Not beside the words in place of a number.
                          if (hasText || gauge != null || estimate != null)
                            Text(
                              strings.ft,
                              style: _valueStyle.copyWith(
                                color: Theme.of(context)
                                    .inputDecorationTheme
                                    .hintStyle
                                    ?.color,
                              ),
                            ),
                          SizedBox.square(
                            dimension: kMinInteractiveDimension,
                            child: hasText
                                ? IconButton(
                                    icon: const Icon(Icons.cancel_outlined),
                                    color: Theme.of(context).colorScheme.error,
                                    tooltip: strings.clearLevel,
                                    onPressed: _clearLevel,
                                  )
                                : null,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (!onGauge || hasText)
                Text(
                  _describeLevel(level),
                  style: _smallStyle,
                  textAlign: TextAlign.right,
                ),
              if (_note case final note?) _Notice(note),
              if (!onGauge) ...[
                const SizedBox(height: 8),
                _SetButton(
                  label: strings.setAtEdge,
                  info: strings.edgeInfo,
                  onPressed: _setAtWatersEdge,
                ),
              ],
              const Divider(height: 24),
              if (fix?.speedMps case final speedMps?)
                LabeledRow(
                  label: strings.speedLabel,
                  child: _Value(strings.speed(wholeMph(speedMps))),
                ),
              if (heading != null)
                LabeledRow(
                  label: strings.headingLabel,
                  info: strings.headingInfo,
                  child: _Value(
                    heading.fromCourse
                        ? formatHeading(heading.degrees)
                        : strings.magneticHeading(
                            formatHeading(heading.degrees),
                          ),
                  ),
                ),
              if (fix != null)
                LabeledRow(
                  label: strings.positionLabel,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _Value(formatLatitude(fix.lat)),
                      _Value(formatLongitude(fix.lon)),
                    ],
                  ),
                ),
              if (fix?.accuracyM case final accuracyM?)
                LabeledRow(
                  label: strings.accuracyLabel,
                  info: strings.accuracyInfo,
                  child: _Value(
                    strings.feet((accuracyM * feetPerMetre).ceil()),
                  ),
                ),
              LabeledRow(
                label: strings.gpsLevelLabel,
                info: strings.gpsLevelInfo,
                child: _Value(
                  estimate == null
                      ? strings.noGpsEstimate
                      : '${formatGpsLevel(estimate.feet)} ${strings.ft}',
                ),
              ),
            ],
          ),
        ),
      ),
      // Outside the scrolling part, so it is always in view.
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Text(
            strings.caution,
            style: _smallStyle,
            textAlign: TextAlign.center,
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
    if (depth == null) {
      // Read out together, so that the wait comes with its reason.
      return [
        MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _Message(strings.awaitingCalibration),
              Text(switch (_estimator.timeLeft) {
                null => strings.gpsNotStarted,
                final left => strings.gpsNotReady(formatTimeLeft(left)),
              }, style: _smallStyle),
            ],
          ),
        ),
      ];
    }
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
        LabeledRow(
          label: strings.shallowestLabel,
          info: strings.shallowestInfo,
          child: _Value(
            strings.shallowest(
              shallowest is DryOrVeryShallow
                  ? strings.dry
                  : _describeDepth(shallowest),
              radiusFt,
            ),
          ),
        ),
      if (fix.accuracyM case final accuracyM? when accuracyM > maxNearbyRadiusM)
        _Notice(
          strings.wideAccuracy((accuracyM * feetPerMetre).ceil(), radiusFt),
        ),
    ];
  }

  String _describeLevel(LevelInUse? level) {
    if (level == null) {
      final saved = _saved;
      if (saved == null) return strings.noLevel;
      return strings.staleLevel(
        formatAge(widget.now().difference(saved.setAt)),
      );
    }
    final describe = switch (level.source) {
      null => null,
      LevelSource.typed => strings.typedLevel,
      LevelSource.detected => strings.detectedLevel,
      LevelSource.usgs => strings.usgsLevel,
      LevelSource.state => strings.stateLevel,
    };
    if (describe == null) return strings.liveGpsLevel;
    return describe(formatAge(level.age!));
  }
}

String _feetText(SavedLevel level) => level.feet.toStringAsFixed(1);

String _fieldText(SavedLevel? level) => level == null ? '' : _feetText(level);

bool _isPoor(Fix fix) => (fix.accuracyM ?? 0) > worstAccuracyM;

String _describeDepth(Depth depth) => switch (depth) {
  NoReading() => strings.noReading,
  DryOrVeryShallow() => strings.dryOrVeryShallow,
  DepthFeet(feet: 0) => strings.underOneFoot,
  DepthFeet(:final feet) => strings.feet(feet),
};

const _bigSize = 112.0;
const _bigHeight = 1.1;
const _smallStyle = TextStyle(fontSize: 16);
const _valueStyle = TextStyle(fontSize: 18);

class _Value extends StatelessWidget {
  const _Value(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(text, style: _valueStyle);
}

/// Something the user must not miss, such as why a button did nothing.
class _Notice extends StatelessWidget {
  const _Notice(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Text(
      text,
      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
    ),
  );
}

/// The button that works out the level, with its explanation.
class _SetButton extends StatelessWidget {
  const _SetButton({
    required this.label,
    required this.info,
    required this.onPressed,
  });

  final String label;
  final String info;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: OutlinedButton(
          onPressed: onPressed,
          child: Text(label, style: _valueStyle),
        ),
      ),
      InfoButton(label: label, text: info),
    ],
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
      style: const TextStyle(
        fontSize: _bigSize,
        height: _bigHeight,
        fontWeight: FontWeight.bold,
      ),
    ),
  );
}
