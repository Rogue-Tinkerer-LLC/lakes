import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'about_page.dart';
import 'compass.dart';
import 'depth_map.dart';
import 'format.dart';
import 'heading.dart';
import 'info_button.dart';
import 'lake.dart';
import 'level.dart';
import 'location.dart';
import 'map_page.dart';
import 'menu_drawer.dart';
import 'strings.dart' as strings;

// Provisional.
const worstAccuracyM = 100.0;

/// How long the map stays empty for the first good position. A GPS that ran a
/// short while ago takes a few seconds. One that did not can take a minute, and
/// indoors none may ever come: longer than this, an empty map looks broken.
const firstFixWait = Duration(seconds: 10);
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
  final DateTime Function() now;

  @override
  State<DepthScreen> createState() => _DepthScreenState();
}

class _DepthScreenState extends State<DepthScreen> {
  late final TextEditingController _field;
  final _fieldFocus = FocusNode();
  late final StreamSubscription<LocationUpdate> _location;

  /// Null while the app is off screen, so that the sensor can rest.
  StreamSubscription<double>? _compass;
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

  /// Whether the map still waits for the first good position. The whole lake,
  /// shown only until then, would be a flash.
  bool _awaitsBoat = true;
  Timer? _boatWait;

  /// Whether the heading is the GPS course, and not where the phone points.
  bool _onCourse = false;

  /// Apart from the rest of the screen, since it changes many times a second.
  final _heading = ValueNotifier<double?>(null);

  /// Counts the changes to this screen, for the map's page to follow.
  final _changes = ValueNotifier(0);

  @override
  void initState() {
    super.initState();
    _saved = widget.savedLevel;
    _field = TextEditingController(text: _fieldText(_saved));
    _fieldFocus.addListener(_onFieldFocus);
    _dropOldLevel();
    _location = widget.location.listen(_onLocation);
    // The app can be left while it starts. onShow covers the return.
    final lifecycleState = WidgetsBinding.instance.lifecycleState;
    if (lifecycleState != AppLifecycleState.hidden &&
        lifecycleState != AppLifecycleState.paused) {
      _startCompass();
    }
    // Keeps ages current and notices when fixes stop coming.
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
    _lifecycle = AppLifecycleListener(
      onShow: _startCompass,
      onHide: _stopCompass,
      onResume: _askGauge,
    );
    unawaited(_askGauge());
  }

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _changes.value++;
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _tick.cancel();
    _typing?.cancel();
    _boatWait?.cancel();
    _compass?.cancel();
    _location.cancel();
    _heading.dispose();
    _changes.dispose();
    _field.dispose();
    _fieldFocus.dispose();
    super.dispose();
  }

  Future<void> _askGauge() async {
    final asked = _gaugeAsked;
    // Either way, since the clock can be set back.
    if (asked != null && widget.now().difference(asked).abs() < gaugeInterval) {
      return;
    }
    final started = _gaugeAsked = widget.now();
    final level = await widget.fetchGaugeLevel();
    // A later lookup knows better, whichever of them ends last.
    if (!mounted || _gaugeAsked != started) return;
    setState(() {
      _gaugeFailed = level == null;
      if (level == null) return;
      _gauge = level;
    });
    if (level != null) widget.onGaugeLevelChanged(level);
  }

  void _startCompass() => _compass ??= widget.compass.listen(
    _onCompass,
    onError: (_) => _onCompass(null),
  );

  /// Forgets the last reading, which would be old by the return.
  void _stopCompass() {
    _compass?.cancel();
    _compass = null;
    _onCompass(null);
  }

  void _onCompass(double? degrees) {
    _compassDeg = degrees;
    _updateHeading();
  }

  void _updateHeading() {
    final courseDeg = _fix?.courseDeg;
    final heading = _onCourse && courseDeg != null
        ? magneticFromTrue(courseDeg, widget.lake.declinationDeg)
        : _compassDeg;
    final shown = _heading.value;
    // The sensor never rests, and each change is a run of frames to draw.
    // Measured from what is shown, so that a slow turn still adds up.
    if (heading != null &&
        shown != null &&
        turnBetween(shown, heading).abs() < 1) {
      return;
    }
    _heading.value = heading;
  }

  void _onTick() {
    setState(() {
      final arrived = _fixArrived;
      // Either way, since the clock can be set back.
      if (_fix != null &&
          arrived != null &&
          widget.now().difference(arrived).abs() > maxFixAge) {
        _dropFix(NoFixReason.waiting);
      }
      _dropOldLevel();
    });
  }

  void _onLocation(LocationUpdate update) {
    setState(() {
      _awaitBoat(update);
      switch (update) {
        case NoFix(:final reason):
          _dropFix(reason);
        case GotFix(:final fix):
          // A delayed position must not replace a newer one.
          if (_fix?.time.isAfter(fix.time) ?? false) return;
          _fix = fix;
          _fixArrived = widget.now();
          _tooShallowSince = tooShallowSince(
            _tooShallowSince,
            time: fix.time,
            speedMps: fix.speedMps,
            // A fix too rough to show a depth says nothing about the level.
            floorFt: _isPoor(fix)
                ? null
                : widget.lake.floor.floorFt(fix.lat, fix.lon),
            levelFt: _level?.feet,
          );
          _onCourse = followsCourse(
            was: _onCourse,
            speedMps: fix.speedMps,
            courseDeg: fix.courseDeg,
          );
          _updateHeading();
      }
    });
  }

  void _awaitBoat(LocationUpdate update) {
    if (!_awaitsBoat) return;
    final onItsWay = switch (update) {
      NoFix(:final reason) => reason == NoFixReason.waiting,
      // The first ones are often rough.
      GotFix(:final fix) => _isPoor(fix),
    };
    if (onItsWay) {
      // Not from the start, when the phone may still be asking for permission.
      _boatWait ??= Timer(
        firstFixWait,
        () => setState(() => _awaitsBoat = false),
      );
    } else {
      _boatWait?.cancel();
      _awaitsBoat = false;
    }
  }

  void _dropFix(NoFixReason reason) {
    _fix = null;
    _tooShallowSince = null;
    _noFixReason = reason;
    _onCourse = false;
    _updateHeading();
  }

  /// The gauge level while it is good to use.
  SavedLevel? get _freshGauge =>
      (_gauge?.isFresh(widget.now()) ?? false) ? _gauge : null;

  LevelInUse? get _level => levelInUse(_saved, _gauge, widget.now());

  bool get _isTyping => _typing?.isActive ?? false;

  /// The entered level while it is good to use.
  SavedLevel? get _freshSaved =>
      (_saved?.isFresh(widget.now()) ?? false) ? _saved : null;

  void _useLevel(SavedLevel level) {
    setState(() {
      _saved = level;
      _note = null;
      _tooShallowSince = null;
    });
    widget.onLevelChanged(level);
  }

  /// Makes room to type. The level stays until a good one replaces it.
  void _clearText() {
    _typing?.cancel();
    _field.clear();
    setState(() => _note = null);
  }

  /// An entered level past its life goes, from storage too.
  void _dropOldLevel() {
    if (_saved != null && _freshSaved == null && !_isTyping) {
      _field.clear();
      _saved = null;
      _note = null;
      widget.onLevelChanged(null);
    }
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
    // Before the next tick, so that an ended level is not written back.
    setState(_dropOldLevel);
    // As the app writes it, which fits the field at any text size. Not before
    // the typing ends, since it would move the caret.
    final text = _fieldText(_saved);
    if (_saved != null && _field.text != text) {
      // For the icon that comes with text.
      setState(() => _field.text = text);
    }
  }

  void _useTyped() {
    _typing?.cancel();
    if (_field.text.trim().isEmpty) {
      setState(() => _note = null);
      return;
    }
    final lake = widget.lake;
    final feet = parseFeet(_field.text, lake.minLevelFt, lake.maxLevelFt);
    if (feet == null) {
      // The level in use stays until a good one replaces it, since a bad one
      // may only be half typed.
      setState(
        () => _note = strings.levelOutOfRange(
          lake.minLevelFt.toStringAsFixed(1),
          lake.maxLevelFt.toStringAsFixed(1),
        ),
      );
      return;
    }
    _useLevel(SavedLevel(feet, LevelSource.typed, widget.now()));
  }

  /// Whether a boat that must be afloat reads as if it were not. The level can
  /// change with no new fix to restart the timer, so it counts too.
  bool get _levelTooLow {
    final fix = _fix;
    final level = _level;
    if (fix == null || level == null) return false;
    final floorFt = widget.lake.floor.floorFt(fix.lat, fix.lon);
    return levelLooksTooLow(_tooShallowSince, fix.time) &&
        floorFt != null &&
        level.feet - floorFt < afloatMinDepthFt;
  }

  /// Shows no depth that [_read] would not. A level that is not good enough for
  /// the depth here is not good enough for any other place. A position that is
  /// not is only the boat's.
  DepthMap _depthMap({VoidCallback? onOpen}) {
    final fix = _fix;
    final tooLow = _levelTooLow;
    return DepthMap(
      lake: widget.lake,
      fix: fix == null || _isPoor(fix) ? null : fix,
      levelFt: tooLow ? null : _level?.feet,
      noLevel: tooLow ? strings.levelTooLow : strings.enterLevel,
      heading: _heading,
      awaitsBoat: _awaitsBoat,
      onOpen: onOpen,
    );
  }

  /// The page is not under this screen, so it does not rebuild with it.
  Widget _mapPage(BuildContext _) => ListenableBuilder(
    listenable: _changes,
    builder: (_, _) => MapPage(map: _depthMap(), reading: _read()),
  );

  /// What is left of the screen after the depth, the water level, the caution,
  /// and the compass. Goes by the whole screen, so that the keyboard does not
  /// change it.
  double _mapHeight(BuildContext context) {
    final screen = MediaQuery.sizeOf(context).height;
    final text = MediaQuery.textScalerOf(context);
    final room =
        screen -
        MediaQuery.viewPaddingOf(context).vertical -
        text.scale(_besideMap);
    // The legend, which grows with the text, is part of it.
    return min(max(room, 120 + text.scale(70)), screen * 0.4);
  }

  @override
  Widget build(BuildContext context) {
    final fix = _fix;
    final level = _level;
    final gauge = _freshGauge;
    final saved = _freshSaved;
    final onGauge = saved == null && gauge != null && !_gaugeFailed;
    final hasText = _field.text.isNotEmpty;
    // An entered level in use shows in an emptied field, not the gauge's.
    final hinted = hasText ? gauge : saved ?? gauge;

    // With large text, or on a phone on its side, the compass would leave the
    // rows too little room, so it scrolls with them.
    final pinCompass =
        MediaQuery.sizeOf(context).height >=
        MediaQuery.textScalerOf(context).scale(600);
    // Not inside the SafeArea, which hides the bars it has made room for.
    final mapHeight = _mapHeight(context);
    final spoken = _heading.value;
    // The words change with the screen, once a second, and not with the dial.
    final compass = Semantics(
      container: true,
      excludeSemantics: true,
      label: spoken == null
          ? strings.noHeading
          : strings.heading(spokenHeading(spoken)),
      child: ValueListenableBuilder(
        valueListenable: _heading,
        builder: (context, heading, _) => Compass(heading: heading),
      ),
    );

    return Scaffold(
      appBar: AppBar(
        // Smaller on a narrow phone, rather than cut short.
        title: const FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(strings.mainTitle),
        ),
      ),
      drawer: MenuDrawer(
        map: _mapPage,
        about: (_) => AboutPage(lake: widget.lake),
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final labelWidth = _labelWidth(context, constraints.maxWidth - 32);
            return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: _sides,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        // A minimum, so that what is below stays put as this
                        // changes. It holds a depth and its Shallow row. The
                        // rare accuracy warning moves the rest, rather than
                        // leave a gap for it always.
                        minHeight:
                            MediaQuery.textScalerOf(context).scale(_bigSize) *
                                _bigHeight +
                            stackedRowHeight(
                              context,
                              label: strings.shallowestLabel,
                              value: _keepUnits(_widestShallowest),
                              valueStyle: _valueStyle,
                              width: constraints.maxWidth - 32,
                            ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: _depthLines(_read()),
                      ),
                    ),
                  ),
                  // From edge to edge.
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: SizedBox(
                      height: mapHeight,
                      child: _depthMap(
                        onOpen: () => Navigator.of(context)
                            .push(MaterialPageRoute<void>(builder: _mapPage)),
                      ),
                    ),
                  ),
                  Padding(
                    padding: _sides,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        LabeledRow(
                          label: strings.levelLabel,
                          info: strings.levelInfo,
                          labelWidth: labelWidth,
                          note: level == null || (onGauge && !hasText)
                              ? null
                              : Text(
                                  _describeLevel(level),
                                  style: _smallStyle,
                                  textAlign: TextAlign.right,
                                ),
                          child: Semantics(
                            container: true,
                            label: strings.levelLabel,
                            child: TextField(
                              controller: _field,
                              focusNode: _fieldFocus,
                              style: _valueStyle,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              onChanged: _onTyped,
                              onSubmitted: (_) => _finishTyping(),
                              // The iPhone's number pad has no key that closes
                              // it. Not the scope's unfocus, which remembers
                              // the field and hands it back when a dialog or
                              // page closes.
                              onTapOutside: (_) => _fieldFocus.unfocus(),
                              decoration: InputDecoration(
                                border: const OutlineInputBorder(),
                                isDense: true,
                                hintText: hinted == null
                                    ? null
                                    : _feetText(hinted),
                                // Not suffixText, which hides itself and moves.
                                suffixIcon: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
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
                                              icon: const Icon(
                                                Icons.cancel_outlined,
                                              ),
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .error,
                                              tooltip: strings.clearLevel,
                                              onPressed: _clearText,
                                            )
                                          : null,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (_note case final note?) _Notice(note),
                        const Divider(height: 24),
                        if (fix?.speedMps case final speedMps?)
                          _valueRow(
                            strings.speedLabel,
                            labelWidth: labelWidth,
                            strings.speed(wholeMph(speedMps)),
                          ),
                        if (fix != null)
                          LabeledRow(
                            label: strings.positionLabel,
                            labelWidth: labelWidth,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              // The largest text can be wider than the screen.
                              children: [
                                for (final coordinate in [
                                  formatLatitude(fix.lat),
                                  formatLongitude(fix.lon),
                                ])
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: _Value(coordinate),
                                  ),
                              ],
                            ),
                          ),
                        if (!pinCompass) ...[
                          const SizedBox(height: 24),
                          compass,
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
      // Outside the scrolling part, so it is always in view. The compass is cut
      // off by the bottom of the screen, so the words go above it.
      bottomNavigationBar: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Text(
                strings.caution,
                style: _smallStyle,
                textAlign: TextAlign.center,
              ),
            ),
            if (pinCompass) compass,
          ],
        ),
      ),
    );
  }

  /// The room every row gives its label, or null where some row could not then
  /// show its value on one line, and all of them stack.
  ///
  /// Goes by the widest value of each row, not the one it shows now, so that
  /// the rows do not rearrange themselves as the boat moves.
  double? _labelWidth(BuildContext context, double width) {
    double value(String text, [TextStyle style = _valueStyle]) =>
        textWidth(context, text, style);
    final label = [
      width * 2 / 5,
      labelWidth(context, strings.levelLabel, info: true),
      labelWidth(context, strings.positionLabel, info: false),
    ].reduce(max);
    final widest = [
      value(
            widget.lake.maxLevelFt.toStringAsFixed(1),
            Theme.of(context).textTheme.bodyLarge!.merge(_valueStyle),
          ) +
          value(strings.ft) +
          kMinInteractiveDimension +
          _fieldPadding,
      value('104°44\'44.4"W'),
    ].reduce(max);
    return label + widest > width ? null : label;
  }

  /// The depth in words, or why there is none.
  Reading _read() {
    Reading message(String text) => (text: text, shallow: null, notice: null);
    final fix = _fix;
    final level = _level;
    if (fix == null) {
      return message(switch (_noFixReason) {
        NoFixReason.waiting => switch (_fixArrived) {
          null => strings.waitingForGps,
          final arrived => strings.lostGps(
            // Not below zero, when the clock has been set back.
            formatFixAge(
              Duration(
                seconds: max(0, widget.now().difference(arrived).inSeconds),
              ),
            ),
          ),
        },
        NoFixReason.locationOff => strings.locationOff,
        NoFixReason.permissionDenied => strings.permissionDenied,
        NoFixReason.approximateOnly => strings.approximateOnly,
      });
    }
    if (fix.accuracyM case final accuracyM? when _isPoor(fix)) {
      return message(strings.poorAccuracy((accuracyM * feetPerMetre).ceil()));
    }
    if (_levelTooLow) return message(strings.levelTooLow);
    final floorFt = widget.lake.floor.floorFt(fix.lat, fix.lon);
    final depth = depthOver(floorFt, level?.feet);
    if (depth == null) return message(strings.enterLevel);
    if (depth is NoReading) return message(strings.noReading);
    final nearby = widget.lake.floor.floorRangeFt(
      fix.lat,
      fix.lon,
      fix.nearbyRadiusM,
    );
    final radiusFt = (fix.nearbyRadiusM * feetPerMetre).round();
    return (
      text: describeDepth(depth),
      shallow: strings.shallowest(
        describeDepth(depthOver(nearby!.max, level!.feet)!, dry: strings.dry),
        radiusFt,
      ),
      notice: switch (fix.accuracyM) {
        final accuracyM? when accuracyM > maxNearbyRadiusM =>
          strings.wideAccuracy((accuracyM * feetPerMetre).ceil(), radiusFt),
        _ => null,
      },
    );
  }

  List<Widget> _depthLines(Reading reading) {
    final shallow = reading.shallow;
    if (shallow == null) return [_Message(reading.text)];
    return [
      _BigText(reading.text),
      _valueRow(
        strings.shallowestLabel,
        // Too long to share a line with its label, so it has its own.
        labelWidth: null,
        info: strings.shallowestInfo,
        shallow,
      ),
      if (reading.notice case final notice?) _Notice(notice),
    ];
  }
}

String _describeLevel(LevelInUse level) {
  final age = formatAge(level.age);
  return switch (level.source) {
    LevelSource.typed => strings.typedLevel(age),
    LevelSource.usgs => strings.usgsLevel(age),
    LevelSource.state => strings.stateLevel(age),
  };
}

/// Rounded down, as a typed level is, so it never reads as more water. A gauge
/// level has more decimals than that.
String _feetText(SavedLevel level) => parseFeet(
  '${level.feet}',
  double.negativeInfinity,
  double.infinity,
)!.toStringAsFixed(1);

String _fieldText(SavedLevel? level) => level == null ? '' : _feetText(level);

bool _isPoor(Fix fix) => (fix.accuracyM ?? 0) > worstAccuracyM;

/// The longest the Shallow value gets.
final _widestShallowest = strings.shallowest(strings.underOneFoot, 98);

/// The height of everything but the map that should be in view with it.
const _besideMap = 540.0;

const _sides = EdgeInsets.symmetric(horizontal: 16);
const _bigSize = 112.0;
const _bigHeight = 1.1;
const _smallStyle = TextStyle(fontSize: 16);
const _valueStyle = TextStyle(fontSize: 18);

/// What the level field holds beside its number, its unit, and its icon.
const _fieldPadding = 20.0;

LabeledRow _valueRow(
  String label,
  String value, {
  required double? labelWidth,
  String? info,
}) => LabeledRow(
  label: label,
  info: info,
  labelWidth: labelWidth,
  child: _Value(labelWidth == null ? _keepUnits(value) : value),
);

/// For a value under its label, which can wrap, but not between a number and
/// its unit.
String _keepUnits(String value) => value.replaceAll(' ft', '\u00A0ft');

class _Value extends StatelessWidget {
  const _Value(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(text, style: _valueStyle);
}

/// Something the user must not miss, such as a level out of range.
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
