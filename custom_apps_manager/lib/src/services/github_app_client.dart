import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:otzaria_downloads/otzaria_downloads.dart';
import 'package:otzaria_l10n/otzaria_l10n.dart';

import '../models/app_descriptor.dart';
import '../models/github_release.dart';
import '../models/github_source.dart';
import 'custom_app_installer.dart';

/// מדבר עם GitHub עבור תוכנה נוספת: מביא את הגרסה האחרונה, ומוריד ממנה
/// קובץ.
///
/// **זו הפעולה היחידה בחבילה שנוגעת ברשת**, והיא רצה על המחשב המקוון
/// בלבד. כל השאר — התקנה, זיהוי, הפעלה — קורא מהמראה שעל הכונן.
class GithubAppClient {
  GithubAppClient({
    http.Client? httpClient,
    this.timeout = const Duration(seconds: 20),
    this.stallTimeout = const Duration(seconds: 30),
  }) : _http = httpClient ?? http.Client();

  final http.Client _http;

  /// בלי זמן קצוב, מחשב שמחובר לרשת אך בלי מסלול לאינטרנט (captive portal)
  /// היה תולה את הבדיקה ללא הגבלה — אותו לקח מ-`OtzariaReleaseClient`.
  Duration timeout;
  Duration stallTimeout;

  static const int _pageSize = 20;

  Future<GithubRelease?> fetchLatest(
    GithubSource source, {
    bool Function()? isCancelled,
  }) async {
    final releases = await fetchReleases(source, isCancelled: isCancelled);
    final pattern = source.assetPattern;
    if (pattern.isEmpty) return _newest(releases);
    final usable = [
      for (final release in releases)
        if (selectSourceAsset(release, source) != null) release,
    ];
    return _newest(usable) ?? _newest(releases);
  }

  static GithubRelease? _newest(List<GithubRelease> releases) {
    final stable = [
      for (final release in releases)
        if (!release.isPrerelease) release,
    ];
    final pool = stable.isEmpty ? releases : stable;
    if (pool.isEmpty) return null;
    final numbers = [
      for (final release in pool) _numericVersion(release.version),
    ];
    if (numbers.contains(null)) return pool.first;
    var best = 0;
    for (var i = 1; i < pool.length; i++) {
      if (_compareNumeric(numbers[i]!, numbers[best]!) > 0) best = i;
    }
    return pool[best];
  }

  static List<int>? _numericVersion(String version) {
    final numbers = <int>[];
    for (final part in version.split('.')) {
      final number = int.tryParse(part);
      if (number == null || number < 0 || part.startsWith('+')) return null;
      numbers.add(number);
    }
    return numbers;
  }

  static int _compareNumeric(List<int> a, List<int> b) {
    final count = a.length > b.length ? a.length : b.length;
    for (var i = 0; i < count; i++) {
      final left = i < a.length ? a[i] : 0;
      final right = i < b.length ? b[i] : 0;
      if (left != right) return left < right ? -1 : 1;
    }
    return 0;
  }

  Future<List<GithubRelease>> fetchReleases(
    GithubSource source, {
    bool Function()? isCancelled,
  }) async {
    final uri = Uri.parse('${source.releasesApiUrl}?per_page=$_pageSize');
    final decoded = await githubGetJson(
      _http,
      uri,
      timeout: timeout,
      checkCancelled: isCancelled == null
          ? null
          : () => CustomAppDownloadCancelled.check(isCancelled),
      statusError: (status) => AppDescriptorException(
        AppL10n.strings.customAppsDomain.githubStatus(status, '$uri'),
      ),
    );
    if (decoded is! List) {
      throw AppDescriptorException(
        AppL10n.strings.customAppsDomain.githubBadResponse,
      );
    }

    return decoded
        .cast<Map<String, dynamic>>()
        .where((json) => !(json['draft'] as bool? ?? false))
        .map(GithubRelease.fromJson)
        .toList(growable: false);
  }

  /// הקובץ שתואם לתבנית שנשמרה, או `null` כשאין כזה בגרסה הזאת.
  static GithubAsset? selectAsset(GithubRelease release, String pattern) {
    for (final asset in release.assets) {
      if (GithubAssetPattern.matches(pattern, asset.name)) return asset;
    }
    return null;
  }

  /// The file most Windows computers need, or `null` when nothing stands out.
  /// Only a preselection in the form; the user still sees the whole list.
  static GithubAsset? suggestAsset(List<GithubAsset> assets) {
    int? score(String fileName) {
      final name = fileName.toLowerCase();
      if (!CustomAppInstaller.supportsPackageName(name)) return null;
      bool has(String words) =>
          RegExp('(^|[^a-z0-9])($words)([^a-z0-9]|\$)').hasMatch(name);
      if (has(
          r'(arm|aarch|armv|winarm|mac|macos|osx|darwin|linux|android|ios|freebsd)\d*|'
          'source|sources|src|symbols|pdb|debug')) {
        return null;
      }
      // `win32` often names the platform, as in `app-win32-x64.exe`.
      final x86 = has('x86|ia32|i386|i686|win32|32bit|32-bit') &&
          !has('x64|amd64|win64|x86_64|x86-64|64bit|64-bit');
      return (name.endsWith('.zip') ? 0 : 8) +
          (name.contains('setup') || name.contains('install') ? 4 : 0) +
          (name.endsWith('.exe') ? 1 : 0) -
          (name.contains('portable') ? 6 : 0) -
          (x86 ? 3 : 0);
    }

    GithubAsset? best;
    var bestScore = 0;
    for (final asset in assets) {
      final points = score(asset.name);
      if (points == null || (best != null && points <= bestScore)) continue;
      best = asset;
      bestScore = points;
    }
    return best;
  }

  static final _kleiKodeshX64Pattern =
      GithubAssetPattern.fromAssetName('KleiKodeshSetup-v9.1.4-x64.exe');
  static final _kleiKodeshMigrationTag = RegExp(r'^v[1-9]\d+\.\d+\.\d+$');

  /// בוחר לפי התבנית שנשמרה, כולל המעבר הידוע של כלי קודש מגרסה 10.
  static GithubAsset? selectSourceAsset(
    GithubRelease release,
    GithubSource source,
  ) {
    final exact = selectAsset(release, source.assetPattern);
    if (exact != null) return exact;
    if (source.assetPattern != _kleiKodeshX64Pattern ||
        source.owner.toLowerCase() != 'kleikodesh' ||
        source.repo.toLowerCase() != 'kleikodeshproject' ||
        release.isPrerelease ||
        !_kleiKodeshMigrationTag.hasMatch(release.tagName)) {
      return null;
    }

    final name = 'KleiKodeshSetup-${release.tagName}.exe';
    for (final asset in release.assets) {
      if (asset.name == name) return asset;
    }
    return null;
  }

  /// מוריד בזרימה ומחזיר SHA-256; חלקי נשמר בנפרד כדי לא להיראות מוכן להתקנה.
  /// digest שגיטהאב פרסם נבדק כאן, כי במחשב המנותק אין מאיפה להוריד שוב.
  Future<String> download(
    GithubAsset asset,
    String destinationPath, {
    void Function(int received, int total)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final result = await downloadFile(
      client: _http,
      url: asset.downloadUrl,
      destinationPath: destinationPath,
      expectedSize: asset.sizeBytes,
      connectTimeout: timeout,
      stallTimeout: stallTimeout,
      onProgress: onProgress,
      checkCancelled: isCancelled == null
          ? null
          : () => CustomAppDownloadCancelled.check(isCancelled),
      calculateSha256: true,
      statusError: (status) => AppDescriptorException(
          AppL10n.strings.customAppsDomain.downloadFailed(status)),
      sizeError: (actual, expected) => AppDescriptorException(
          AppL10n.strings.appDomain.installerSizeMismatch(actual, expected)),
    );
    final file = File(destinationPath);
    final actual = result.sha256!;
    if (asset.sha256 case final expected? when expected != actual) {
      await file.delete();
      throw AppDescriptorException(
          AppL10n.strings.customAppsDomain.downloadDigestMismatch(asset.name));
    }
    return actual;
  }

  void dispose() => _http.close();
}
