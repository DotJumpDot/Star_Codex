import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:star_codex/data/sources/bully/bully_source.dart';

/// Bully Manga adapter parsers against fixtures trimmed from the LIVE pages
/// (probed 2026-12-06 — the site was rebuilt on Next.js; the old `.mc-*`
/// theme's selectors all count 0).
Future<void> main() async {
  final dir = '${Directory.current.path}\\test\\fixtures';
  final feed = await File('$dir\\bully_v2_feed.html').readAsString();
  final search = await File('$dir\\bully_v2_search.html').readAsString();
  final series = await File('$dir\\bully_v2_series.html').readAsString();
  final chapter = await File('$dir\\bully_v2_chapter.html').readAsString();

  // Fixed anchor so the relative labels ("วันนี้", "5 วัน") assert exactly.
  final now = DateTime(2026, 12, 6, 12).millisecondsSinceEpoch;
  const day = 86400000; // one day in ms

  group('parseBullyCards', () {
    test('feed cards: title/url/cover/type/chapter hint/date', () {
      final items = parseBullyCards(feed, nowMs: now);
      expect(items.length, 6);
      final first = items.first;
      expect(first.url,
          'https://bully-manga.com/the-necromancer-who-spares-no-expense');
      expect(first.title,
          contains('The Necromancer Who Spares No Expense'));
      expect(
        first.coverUrl,
        'https://bully-manga.com/img/facecat/'
        'the-necromancer-who-spares-no-expense-cover.jpg',
      );
      expect(first.type, 'manhwa'); // "มังงะเกาหลี"
      expect(first.chapterCountHint, 27); // "ตอน 27"
      expect(first.lastUpdatedMs, now); // "วันนี้"
    });

    test('lazy covers: data-src wins; AVIF data-src falls back to src', () {
      final byUrl = {
        for (final s in parseBullyCards(feed, nowMs: now)) s.url: s,
      };
      expect(
        byUrl['https://bully-manga.com/the-academy-survival']!.coverUrl,
        'https://bully-manga.com/img/facecat/the-academy-survival-cover.jpg',
      );
      // Flutter's engine has no AVIF decoder: the lazy AVIF cover must not
      // leak through; the placeholder src renders instead.
      expect(
        byUrl['https://bully-manga.com/investors-who-see-the-future']!.coverUrl,
        'https://bully-manga.com/static/images/default-cover.webp',
      );
    });

    test('meta variants map to manhwa/manhua/manga', () {
      final byUrl = {
        for (final s in parseBullyCards(feed, nowMs: now)) s.url: s,
      };
      expect(
          byUrl['https://bully-manga.com/my-golden-traits-can-evolve-infinitely']!
              .type,
          'manhua'); // "มังงะจีน"
      expect(
          byUrl['https://bully-manga.com/barbarians-fantasy-world']!.type,
          'manga'); // "มังงะ · ผจญภัย"
      expect(
          byUrl['https://bully-manga.com/the-academy-survival']!.type,
          'manhwa'); // "มังงะเกาหลี · ต่อสู้"
    });

    test('bare relative stamps anchor N days back', () {
      final byUrl = {
        for (final s in parseBullyCards(feed, nowMs: now)) s.url: s,
      };
      // Overlord's newest row reads "1 วัน"; the old site said "1 วันที่แล้ว".
      expect(byUrl['https://bully-manga.com/overlord-of-insects']!
          .lastUpdatedMs, now - day);
    });

    test('search page renders the same card markup', () {
      final items = parseBullyCards(search, nowMs: now);
      expect(items.length, 1);
      expect(items.single.url, 'https://bully-manga.com/one-piece');
      expect(items.single.title, 'One Piece วันพีช');
      expect(items.single.type, 'manga');
      expect(items.single.chapterCountHint, 1200);
      expect(items.single.lastUpdatedMs, now - 5 * day); // "5 วัน"
    });

    test('chapter-shaped card links are skipped', () {
      const html = '<article class="card" data-slug="x">'
          '<h3 class="card__title"><a href="/x-ep0012">X ตอนที่ 12</a></h3>'
          '</article>';
      expect(parseBullyCards(html), isEmpty);
    });

    test('a non-http card href is skipped, never crashes the listing', () {
      const html = '<article class="card">'
          '<h3 class="card__title"><a href="/ok-series">Ok Series</a></h3>'
          '</article>'
          '<article class="card">'
          '<h3 class="card__title"><a href="javascript:alert(1)">Bad</a></h3>'
          '</article>';
      final items = parseBullyCards(html);
      expect(items.length, 1);
      expect(items.single.title, 'Ok Series');
      expect(items.single.url, 'https://bully-manga.com/ok-series');
    });

    test('an 18+ badge marks the card adult', () {
      const html = '<article class="card">'
          '<h3 class="card__title"><a href="/adult-title">Adult Title</a></h3>'
          '<span>18+</span></article>';
      expect(parseBullyCards(html).single.isAdult, isTrue);
    });
    test('day-level labels are flagged — the cards carry no clock time',
        () {
      // A "today" tile is a first-sighting estimate; the flag lets the
      // feed take a date already stored for the same chapter instead.
      final items = parseBullyCards(feed, nowMs: now);
      expect(items.every((s) => s.lastUpdatedIsDayLevel), isTrue);
      expect(parseBullyRecentStamps(feed, nowMs: now).every((s) => s.dayLevel),
          isTrue);

      expect(bullyLabelIsDayLevel('วันนี้'), isTrue);
      expect(bullyLabelIsDayLevel('เมื่อวาน'), isTrue);
      expect(bullyLabelIsDayLevel('2 วัน'), isTrue);
      expect(bullyLabelIsDayLevel('3 สัปดาห์'), isTrue);
      expect(bullyLabelIsDayLevel('18 นาทีที่แล้ว'), isFalse);
      expect(bullyLabelIsDayLevel('5 ชั่วโมงที่แล้ว'), isFalse);
      expect(bullyLabelIsDayLevel('เมื่อสักครู่'), isFalse);
      expect(bullyLabelIsDayLevel(''), isFalse);
    });
  });

  group('parseBullyGenres', () {
    test('facet nav terms, "all" excluded, deduped', () {
      final genres = parseBullyGenres(feed);
      final terms = [for (final g in genres) g.term];
      expect(terms.length, 31);
      expect(terms, containsAll(['Action', 'Manhwa', 'Manhua', 'Dojin']));
      expect(terms, isNot(contains('all')));
      expect(terms.toSet().length, terms.length);
      expect(genres.first.name, 'ต่อสู้');
    });
  });

  group('parseBullyDetail', () {
    test('title prefix stripped + type/tags/description/cover', () {
      final d = parseBullyDetail(
        series,
        'https://bully-manga.com/one-piece',
        nowMs: now,
      )!;
      expect(d.title, 'One Piece วันพีช'); // "มังงะ เรื่อง " stripped
      expect(d.type, 'manga');
      expect(d.status, isNull); // the rebuilt page shows no status
      expect(d.tags, containsAll(['ต่อสู้', 'ผจญภัย', 'โศกนาฏกรรม']));
      expect(d.description, startsWith('One Piece: ผจญภัย'));
      expect(d.description, isNot(contains('**')));
      expect(d.coverUrl, 'https://bully-manga.com/img/facecat/one-piece-cover.jpg');
    });

    test('server window fills to the site total (1,200 chapters)', () {
      final d = parseBullyDetail(
        series,
        'https://bully-manga.com/one-piece',
        nowMs: now,
      )!;
      expect(d.chapters.length, 1200);
      expect(d.chapters.first.number, 1);
      expect(d.chapters.last.number, 1200);
      expect(d.chapters.first.url, 'https://bully-manga.com/one-piece-ep0001');
      expect(d.chapters.last.url, 'https://bully-manga.com/one-piece-ep1200');
      expect(d.chapters.last.title, 'ตอนที่ 1200'); // "ล่าสุด" badge stripped
      // The header's exact "อัปเดต" time belongs to the newest chapter —
      // its row label ("5 วัน") is only day-precise (2026-12-06 fix: a
      // "today" row used to read as the fetch moment on every open).
      expect(
        d.chapters.last.uploadedAt,
        DateTime(2026, 11, 30, 9, 12, 13).millisecondsSinceEpoch,
      );
      // Every other row keeps its relative label.
      expect(d.chapters[1198].uploadedAt, now - 7 * day); // "1 สัปดาห์"
      expect(d.chapters.first.uploadedAt, isNull); // synthesized row
    });

    test('without the header datetime the newest row keeps its label', () {
      final noStats = series.replaceFirst(
        ' dateTime="2026-11-30T09:12:13"',
        '',
      );
      final d = parseBullyDetail(
        noStats,
        'https://bully-manga.com/one-piece',
        nowMs: now,
      )!;
      expect(d.chapters.last.uploadedAt, now - 5 * day); // "5 วัน"
    });

    test('a page without a series title returns null', () {
      expect(
        parseBullyDetail('<html><body><p>nothing</p></body></html>',
            'https://bully-manga.com/nope'),
        isNull,
      );
    });
  });

  group('parseBullyPages', () {
    test('flight payload images array, in order, absolutized', () {
      final urls = parseBullyPages(chapter);
      expect(urls.length, 17);
      expect(urls.first,
          'https://bully-manga.com/img/backcat/one-piece-ep1200_1.jpg');
      expect(urls[1],
          'https://bully-manga.com/img/backcat/one-piece-ep1200_2.jpg');
      expect(urls.last,
          'https://bully-manga.com/img/backcat/one-piece-ep1200_17.jpg');
      // The rendered .pg tags are brand placeholders — never page images.
      expect(urls.any((u) => u.contains('bully-logo-512')), isFalse);
    });

    test('a page without the flight payload yields no pages', () {
      expect(parseBullyPages('<html><body></body></html>'), isEmpty);
    });
  });

  group('parseBullyRecentStamps', () {
    test('feed rows carry anchored stamps for the browse chips', () {
      final stamps = parseBullyRecentStamps(feed, nowMs: now);
      expect(stamps.length, 6);
      expect(stamps.first.url,
          'https://bully-manga.com/the-necromancer-who-spares-no-expense');
      expect(stamps.first.stampMs, now);
      expect(stamps.every((s) => s.stampMs > 0), isTrue);
    });
  });

  group('bullyStampMs', () {
    test('today/yesterday/bare units resolve; garbage is null', () {
      expect(bullyStampMs('วันนี้', nowMs: now), now);
      expect(bullyStampMs('เมื่อวาน', nowMs: now), now - day);
      expect(bullyStampMs('5 วัน', nowMs: now), now - 5 * day);
      expect(bullyStampMs('1 สัปดาห์', nowMs: now), now - 7 * day);
      expect(bullyStampMs('ตุลาคม 18, 2026', nowMs: now), isNull);
      expect(bullyStampMs('', nowMs: now), isNull);
    });
  });

  group('bullyChapterUrl', () {
    test('stored /<slug>-ep<N> URLs are requested as-is', () {
      // The old site already used this shape, so stored rows resolve with
      // no rewrite shim.
      expect(bullyChapterUrl('https://bully-manga.com/one-piece-ep1200'),
          'https://bully-manga.com/one-piece-ep1200');
      expect(bullyChapterUrl('https://bully-manga.com/chainsaw-man-ep0001'),
          'https://bully-manga.com/chainsaw-man-ep0001');
    });
  });
}
