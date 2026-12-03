import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:star_codex/ui/cover_hero.dart';
import 'package:star_codex/ui/detail/detail_skeleton.dart';

/// Cover → detail flight (user request 2026-12-03). One widget test per
/// file (shared font/asset caches hang a second one) — the cases run in
/// sequence inside one test.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  testWidgets('cover hero: pairing, animations-off, one tag per route, '
      'skeleton shows the remembered cover', (tester) async {
    // 1. The system "remove animations" setting disables the flight.
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: Builder(
          builder: (context) => Directionality(
            textDirection: TextDirection.ltr,
            child: CoverHero.wrap(
              context,
              seriesId: 3,
              child: const SizedBox(width: 10, height: 10),
            ),
          ),
        ),
      ),
    );
    expect(find.byType(Hero), findsNothing);
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: false),
        child: Builder(
          builder: (context) => Directionality(
            textDirection: TextDirection.ltr,
            child: CoverHero.wrap(
              context,
              seriesId: 3,
              child: const SizedBox(width: 10, height: 10),
            ),
          ),
        ),
      ),
    );
    expect(
      find.byWidgetPredicate(
        (w) => w is Hero && w.tag == CoverHero.tag(3),
      ),
      findsOneWidget,
    );

    // 2. Two routes with the same tag fly — both Heroes stay mounted and
    //    nothing throws.
    Widget page(BuildContext context, bool home) => Scaffold(
          body: Center(
            child: Builder(
              builder: (context) => CoverHero.wrap(
                context,
                seriesId: 7,
                child: const SizedBox(width: 80, height: 110),
              ),
            ),
          ),
          floatingActionButton: home
              ? FloatingActionButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => page(context, false),
                    ),
                  ),
                  child: const Icon(Icons.open_in_new),
                )
              : null,
        );
    await tester.pumpWidget(
      MaterialApp(home: Builder(builder: (context) => page(context, true))),
    );
    // (A FloatingActionButton is a Hero too — count OUR tag only.)
    Finder flightHeroes() => find.byWidgetPredicate(
          (w) => w is Hero && w.tag == CoverHero.tag(7),
          skipOffstage: false,
        );
    expect(flightHeroes(), findsOneWidget);
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pump(); // route pushed, flight starts
    await tester.pump(const Duration(milliseconds: 400)); // flight lands
    expect(flightHeroes(), findsNWidgets(2));
    expect(tester.takeException(), isNull);

    // 3. A tag may exist ONCE per route: the shell's rule (hidden tabs sit
    //    under a disabled HeroMode) is what keeps the collector happy when
    //    the same series is in two lists. Offstage is NOT enough.
    await tester.pumpWidget(const SizedBox());
    Widget twoCovers({required bool guardSecond}) => Scaffold(
          body: Row(
            children: [
              Hero(
                tag: CoverHero.tag(9),
                child: const SizedBox(width: 40, height: 40),
              ),
              if (guardSecond)
                HeroMode(
                  enabled: false,
                  child: Hero(
                    tag: CoverHero.tag(9),
                    child: const SizedBox(width: 40, height: 40),
                  ),
                )
              else
                Offstage(
                  offstage: true,
                  child: Hero(
                    tag: CoverHero.tag(9),
                    child: const SizedBox(width: 40, height: 40),
                  ),
                ),
            ],
          ),
          floatingActionButton: FloatingActionButton(
            onPressed: () => Navigator.of(tester.element(
              find.byType(Scaffold).first,
            )).push(
              MaterialPageRoute<void>(
                builder: (_) => const Scaffold(body: SizedBox()),
              ),
            ),
            child: const Icon(Icons.open_in_new),
          ),
        );
    await tester.pumpWidget(
      MaterialApp(home: twoCovers(guardSecond: true)),
    );
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pump();
    expect(
      tester.takeException(),
      isNull,
      reason: 'a disabled HeroMode keeps the duplicate tag out',
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      MaterialApp(home: twoCovers(guardSecond: false)),
    );
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pump();
    expect(
      tester.takeException(),
      isA<FlutterError>(),
      reason: 'an offstage duplicate still reaches the hero collector — '
          'why the shell wraps every hidden tab in HeroMode(enabled: false)',
    );

    // 4. The detail skeleton shows the remembered cover inside the Hero
    //    in its FIRST frame (the flight can only start there).
    await tester.pumpWidget(const SizedBox());
    CoverHero.forgetPaths();
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: DetailSkeleton())),
    );
    expect(find.byType(Hero), findsNothing, reason: 'nothing remembered yet');
    CoverHero.rememberPath(11, 'does-not-exist.webp');
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: DetailSkeleton(coverSeriesId: 11)),
      ),
    );
    expect(
      find.byWidgetPredicate(
        (w) => w is Hero && w.tag == CoverHero.tag(11),
      ),
      findsOneWidget,
    );
    expect(CoverHero.pathFor(11), 'does-not-exist.webp');
    CoverHero.forgetPaths();
  });
}
