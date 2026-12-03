import 'package:flutter/services.dart' show AssetManifest, rootBundle;
import 'package:flutter_test/flutter_test.dart';

/// The six Thai-capable picker families ship as assets (2026-12-04 perf
/// batch), so google_fonts finds them in the asset manifest first and never
/// waits for a runtime download (nor re-flows text when one lands).
///
/// google_fonts resolves a variant by matching an asset whose filename ENDS
/// WITH `"<Family>-<Variant>"` (google_fonts_base.dart
/// findFamilyWithVariantAssetPath), so the exact names below are the
/// contract.
const _expected = {
  'Sarabun': ['Regular', 'Medium', 'SemiBold', 'Bold'],
  'Prompt': ['Regular', 'Medium', 'SemiBold', 'Bold'],
  'Kanit': ['Regular', 'Medium', 'SemiBold', 'Bold'],
  'IBMPlexSansThai': ['Regular', 'Medium', 'SemiBold', 'Bold'],
  'NotoSansThai': ['Regular', 'Medium', 'SemiBold', 'Bold'],
  'BaiJamjuree': ['Regular', 'Medium', 'SemiBold', 'Bold'],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('bundled fonts are in the asset manifest', (tester) async {
    final manifest =
        await AssetManifest.loadFromAssetBundle(rootBundle);
    final assets = manifest.listAssets();

    for (final entry in _expected.entries) {
      for (final variant in entry.value) {
        final name = '${entry.key}-$variant.ttf';
        expect(
          assets.where((a) => a.endsWith(name)),
          isNotEmpty,
          reason: '$name must be bundled (google_fonts matches on the name)',
        );
      }
    }

    // The Latin-only families stay runtime-fetched on purpose: bundling
    // them too would grow the APK for fonts most users never pick.
    expect(
      assets.where((a) => a.endsWith('Poppins-Regular.ttf')),
      isEmpty,
    );
  });
}
