import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simple_money/data/backup/wallpaper_sync_local.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'new offline selection queues for first linked account, never another',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final local = await WallpaperSyncLocal.select(prefs, 'photo', null);
      expect(
        WallpaperSyncLocal.action(prefs, local, 'photo', 'owner-a'),
        WallpaperSyncAction.upload,
      );
      final bound = local.linked('owner-a', pending: true);
      expect(await WallpaperSyncLocal.replace(prefs, local, bound), isTrue);
      expect(
        WallpaperSyncLocal.action(prefs, bound, 'photo', 'owner-b'),
        WallpaperSyncAction.none,
      );
      final clean = bound.linked('owner-a', pending: false, digest: 'digest');
      await WallpaperSyncLocal.replace(prefs, bound, clean);
      expect(
        WallpaperSyncLocal.action(prefs, clean, 'photo', 'owner-a'),
        WallpaperSyncAction.restore,
      );
      expect(
        WallpaperSyncLocal.action(prefs, null, 'pre-existing', 'owner-a'),
        WallpaperSyncAction.none,
      );
    },
  );
  test('glow suppresses same account, fresh account may restore, no remote deletion', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    expect(
      WallpaperSyncLocal.action(prefs, null, null, 'owner-a'),
      WallpaperSyncAction.restore,
    );
    final glow = await WallpaperSyncLocal.select(prefs, null, 'owner-a');
    expect(
      WallpaperSyncLocal.action(prefs, glow, null, 'owner-a'),
      WallpaperSyncAction.suppress,
    );
    expect(
      WallpaperSyncLocal.action(prefs, glow, null, 'owner-b'),
      WallpaperSyncAction.restore,
    );
    final other = await WallpaperSyncLocal.select(prefs, 'other', 'owner-b');
    expect(
      WallpaperSyncLocal.action(prefs, other, null, 'owner-a'),
      WallpaperSyncAction.none,
    );
  });
  test('stale in-flight sync cannot overwrite a newer choice', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final first = await WallpaperSyncLocal.select(prefs, 'first', 'owner-a');
    final next = await WallpaperSyncLocal.select(prefs, 'second', 'owner-a');
    expect(
      await WallpaperSyncLocal.replace(
        prefs,
        first,
        first.linked('owner-a', pending: false),
      ),
      isFalse,
    );
    expect(WallpaperSyncLocal.read(prefs)?.revision, next.revision);
  });
}
