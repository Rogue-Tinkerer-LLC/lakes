import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'legal_page.dart';
import 'strings.dart' as strings;

/// The date at the top of the bundled terms. A new date asks everyone to agree
/// again, so change it only when the terms change in substance.
const termsVersion = '2027-01-02';

/// The SHA-256 of the bytes of the bundled terms, kept as the record of the
/// exact text a user agreed to. A new hash asks everyone to agree again, so any
/// edit to the file does, even under the same date.
const termsSha256 =
    '9545edfc780423a0a468505ee6a67d0f477d01969c2eeb118fa4b6086f555420';

const _key = 'terms_agreement';

/// Which terms the user agreed to, and when.
class Agreement {
  const Agreement(this.version, this.sha256, this.agreedAt);

  factory Agreement.fromJson(String json) {
    final saved = jsonDecode(json) as Map<String, Object?>;
    return Agreement(
      saved['version'] as String,
      saved['sha256'] as String?,
      DateTime.parse(saved['agreed_at'] as String),
    );
  }

  final String version;

  /// Null in a record from builds 1 to 4, which stored only the date. Such a
  /// user did agree once, so the gate says that the terms have changed.
  final String? sha256;
  final DateTime agreedAt;

  String toJson() => jsonEncode({
    'version': version,
    'sha256': sha256,
    'agreed_at': agreedAt.toUtc().toIso8601String(),
  });
}

/// A value that cannot be read is no agreement, so the user is asked again.
Future<Agreement?> loadAgreement() async {
  try {
    final json = await SharedPreferencesAsync().getString(_key);
    return json == null ? null : Agreement.fromJson(json);
  } catch (_) {
    // A bad cast is an Error, not an Exception, and either would stop startup.
    return null;
  }
}

Future<void> saveAgreement(Agreement agreement) =>
    SharedPreferencesAsync().setString(_key, agreement.toJson());

/// Shows the terms until the user agrees to the current ones, and [start]
/// after that. Nothing [start] sets going runs before then.
class TermsGate extends StatefulWidget {
  const TermsGate({
    super.key,
    required this.agreement,
    required this.start,
    this.now = DateTime.now,
  });

  /// The agreement kept from an earlier run.
  final Agreement? agreement;
  final Widget Function() start;
  final DateTime Function() now;

  @override
  State<TermsGate> createState() => _TermsGateState();
}

class _TermsGateState extends State<TermsGate> {
  late bool _agreed =
      widget.agreement?.version == termsVersion &&
      widget.agreement?.sha256 == termsSha256;

  bool _termsLoaded = false;

  // Kept, so that a rebuild does not start everything again.
  late final Widget _started = widget.start();

  void _agree() {
    setState(() => _agreed = true);
    unawaited(
      saveAgreement(Agreement(termsVersion, termsSha256, widget.now())),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_agreed) return _started;
    return Scaffold(
      appBar: AppBar(title: const Text(strings.termsTitle)),
      // The sentence scrolls with the terms: pinned, large text would leave
      // them no room.
      body: SafeArea(
        child: LegalText(
          asset: termsAsset,
          onLoaded: () => setState(() => _termsLoaded = true),
          header: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  widget.agreement == null
                      ? strings.mustAgree
                      : strings.mustAgreeAgain,
                  style: const TextStyle(fontSize: 16),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.lock_outline),
                  title: const Text(strings.privacyTitle),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const LegalPage(
                        title: strings.privacyTitle,
                        asset: privacyAsset,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton(
            // Nobody can agree to terms that are not on screen.
            onPressed: _termsLoaded ? _agree : null,
            child: const Text(strings.agree, style: TextStyle(fontSize: 18)),
          ),
        ),
      ),
    );
  }
}
