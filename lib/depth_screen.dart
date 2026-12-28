import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'about_page.dart';
import 'depth_map.dart';
import 'drop_panel.dart';
import 'format.dart';
import 'heading.dart';
import 'info_button.dart';
import 'lake.dart';
import 'level.dart';
import 'location.dart';
import 'main_layout.dart';
import 'map_readout.dart';
import 'menu_drawer.dart';
import 'panel_button.dart';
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
  bool _lookingUp = false;
  String? _note;
  final _noteKey = GlobalKey();

  /// Whether a bad level was typed that nothing has yet said was not used.
  bool _refusalUnseen = false;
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

  bool _moving = false;

  /// Apart from the rest of the screen, since it changes many times a second.
  final _heading = ValueNotifier<double?>(null);

  /// Whether the depth and the water level are out over the map.
  bool _panelOpen = false;
  bool _menuOpen = false;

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
  void dispose() {
    _lifecycle.dispose();
    _tick.cancel();
    _typing?.cancel();
    _boatWait?.cancel();
    _compass?.cancel();
    _location.cancel();
    _heading.dispose();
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
    _lookingUp = true;
    final level = await widget.fetchGaugeLevel();
    // A later lookup knows better, whichever of them ends last.
    if (!mounted || _gaugeAsked != started) return;
    setState(() {
      _lookingUp = false;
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
          _moving = isMoving(was: _moving, speedMps: fix.speedMps);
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
    _onCourse = _moving = false;
    _updateHeading();
  }

  /// The gauge level while it is good to use.
  SavedLevel? get _freshGauge =>
      (_gauge?.isFresh(widget.now()) ?? false) ? _gauge : null;

  LevelInUse? get _level => levelInUse(_saved, _gauge, widget.now());

  /// Whether there can be no depth until the user gives a level. Not while the
  /// first lookup may still bring one.
  bool get _needsLevel => _level == null && (!_lookingUp || _gaugeFailed);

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
    _refusalUnseen = false;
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
      _refusalUnseen = true;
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
  DepthMap _depthMap() {
    final fix = _fix;
    final tooLow = _levelTooLow;
    final noLevel = tooLow ? strings.levelTooLow : strings.enterLevel;
    final reading = _read();
    return DepthMap(
      lake: widget.lake,
      fix: fix == null || _isPoor(fix) ? null : fix,
      levelFt: tooLow ? null : _level?.feet,
      noLevel: noLevel,
      heading: _heading,
      moving: _moving,
      awaitsBoat: _awaitsBoat,
      // Without a usable level, the map says so itself.
      readout: reading.text == noLevel ? null : MapReadout(reading),
    );
  }

  void _togglePanel() =>
      _panelOpen ? _closePanel() : setState(() => _panelOpen = true);

  void _closePanel() {
    // Uses what was typed, as leaving the field always does. Not left to the
    // focus, which reports only later.
    _fieldFocus.unfocus();
    _finishTyping();
    if (_refusalUnseen) {
      // Stays this once, or the reason would go away with it.
      _refusalUnseen = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final note = _noteKey.currentContext;
        if (note != null) Scrollable.ensureVisible(note, alignment: 1);
      });
      return;
    }
    setState(() {
      _panelOpen = false;
      // Not beside a good level the next time.
      if (_field.text == _fieldText(_saved)) _note = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    // Not inside the Scaffold, which hides these.
    final keyboard = max(
      0.0,
      MediaQuery.viewInsetsOf(context).bottom -
          MediaQuery.viewPaddingOf(context).bottom,
    );
    return PopScope(
      // Back closes an open menu first.
      canPop: !_panelOpen || _menuOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _closePanel();
      },
      child: Scaffold(
        // The layout makes room for the keyboard.
        resizeToAvoidBottomInset: false,
        appBar: AppBar(
          title: const Text(strings.appName),
          // Or it would change color as the panel scrolls.
          scrolledUnderElevation: 0,
          actions: [
            PanelButton(
              open: _panelOpen,
              alarmed: _needsLevel,
              onPressed: _togglePanel,
            ),
          ],
        ),
        drawer: MenuDrawer(about: (_) => AboutPage(lake: widget.lake)),
        drawerEdgeDragWidth: menuEdge + MediaQuery.paddingOf(context).left,
        onDrawerChanged: (isOpen) {
          setState(() => _menuOpen = isOpen);
          if (isOpen && _panelOpen) _closePanel();
        },
        body: SafeArea(
          // Or the map would grow as the keyboard comes.
          maintainBottomViewPadding: true,
          child: MainLayout(
            keyboard: keyboard,
            map: _depthMap(),
            panel: DropPanel(
              open: _panelOpen,
              onClose: _closePanel,
              child: LayoutBuilder(
                builder: (context, constraints) =>
                    _panelRows(context, constraints.maxWidth),
              ),
            ),
            caution: const Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Text(
                strings.caution,
                style: _smallStyle,
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The depth here, and the water level with its field.
  Widget _panelRows(BuildContext context, double width) {
    final level = _level;
    final gauge = _freshGauge;
    final saved = _freshSaved;
    final onGauge = saved == null && gauge != null && !_gaugeFailed;
    final hasText = _field.text.isNotEmpty;
    // An entered level in use shows in an emptied field, not the gauge's.
    final hinted = hasText ? gauge : saved ?? gauge;
    final labelWidth = _labelWidth(context, width - 32);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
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
                    width: width - 32,
                  ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: _depthLines(_read()),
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
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onChanged: _onTyped,
                    onSubmitted: (_) {
                      _finishTyping();
                      // The reason is right below.
                      _refusalUnseen = false;
                    },
                    // The iPhone's number pad has no key that closes
                    // it. Not the scope's unfocus, which remembers
                    // the field and hands it back when a dialog or
                    // page closes.
                    onTapOutside: (_) => _fieldFocus.unfocus(),
                    decoration: InputDecoration(
                      border: const OutlineInputBorder(),
                      isDense: true,
                      hintText: hinted == null ? null : _feetText(hinted),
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
                                    icon: const Icon(Icons.cancel_outlined),
                                    color: Theme.of(context).colorScheme.error,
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
              if (_note case final note?) _Notice(note, key: _noteKey),
            ],
          ),
        ),
      ],
    );
  }

  /// The room for the label of the water level, or null where its field would
  /// not then fit beside it, and goes below. Goes by the widest level, not the
  /// one it shows now.
  double? _labelWidth(BuildContext context, double width) {
    double value(String text, [TextStyle style = _valueStyle]) =>
        textWidth(context, text, style);
    final label = max(
      width * 2 / 5,
      labelWidth(context, strings.levelLabel, info: true),
    );
    final widest =
        value(
          widget.lake.maxLevelFt.toStringAsFixed(1),
          Theme.of(context).textTheme.bodyLarge!.merge(_valueStyle),
        ) +
        value(strings.ft) +
        kMinInteractiveDimension +
        _fieldPadding;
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
      LabeledRow(
        label: strings.shallowestLabel,
        info: strings.shallowestInfo,
        // Too long to share a line with its label, so it has its own.
        labelWidth: null,
        child: Text(_keepUnits(shallow), style: _valueStyle),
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

const _sides = EdgeInsets.symmetric(horizontal: 16);
const _bigSize = 112.0;
const _bigHeight = 1.1;
const _smallStyle = TextStyle(fontSize: 16);
const _valueStyle = TextStyle(fontSize: 18);

/// What the level field holds beside its number, its unit, and its icon.
const _fieldPadding = 20.0;

/// For a value under its label, which can wrap, but not between a number and
/// its unit.
String _keepUnits(String value) => value.replaceAll(' ft', '\u00A0ft');

/// Something the user must not miss, such as a level out of range.
class _Notice extends StatelessWidget {
  const _Notice(this.text, {super.key});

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
