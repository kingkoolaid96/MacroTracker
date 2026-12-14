import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// The release history exceeds the bounded automatic discovery budget.
class ReleaseHistoryTooLargeException extends FormatException {
  const ReleaseHistoryTooLargeException()
    : super('GitHub release history too large; maintainer action required.');
}

/// Metadata for a release asset; the caller must verify its bytes before use.
class AvailableUpdate {
  const AvailableUpdate({
    required this.versionCode,
    required this.downloadUrl,
    required this.sha256,
    required this.sizeBytes,
  });

  final int versionCode;
  final Uri downloadUrl;

  /// Lowercase hexadecimal SHA-256, without the `sha256:` prefix.
  final String sha256;
  final int sizeBytes;
}

/// Discovers Android update releases, without downloading or installing them.
///
/// The caller owns [client] and is responsible for closing it.
class GithubUpdateClient {
  // The injected client remains owned by the caller.
  GithubUpdateClient({required http.Client client, Uri? endpoint})
    // ignore: prefer_initializing_formals
    : _client = client,
      _endpoint = endpoint ?? Uri.parse(_defaultEndpoint);

  static const _defaultEndpoint =
      'https://api.github.com/repos/kingkoolaid96/MacroTracker/releases?per_page=100';
  // GitHub's Link header uses this repository's immutable numeric API path.
  static const _numericReleaseBase =
      'https://api.github.com/repositories/1481492864/releases?';
  static const _assetName = 'MacroTracker-update-arm64.apk';
  static const _maxAssetBytes = 500 * 1024 * 1024;
  static const _maxResponseBytes = 2 * 1024 * 1024;
  static const _pageSize = 100;
  // Two complete traversals cost at most 50 requests per check, leaving some
  // of GitHub's nominal unauthenticated 60/hour quota for other uses.
  static const _maxPages = 25;
  // Keep comparison state bounded even if every response approaches 2 MiB.
  static const _maxSnapshotBytes = 16 * 1024 * 1024;
  static const _timeout = Duration(seconds: 15);
  static final _tagPattern = RegExp(r'^android-update-([1-9][0-9]*)$');
  static final _digestPattern = RegExp(r'^sha256:[0-9a-fA-F]{64}$');

  final http.Client _client;
  final Uri _endpoint;

  /// Returns the highest valid newer release, or null if no such release exists.
  ///
  /// Transport failures, timeouts, malformed pagination and invalid newer
  /// channel release metadata or unsupported channel tags throw. Older, draft
  /// and unrelated releases are ignored. Published prereleases are included.
  Future<AvailableUpdate?> check({required int installedVersionCode}) async {
    if (_endpoint.scheme != 'https' ||
        _endpoint.host.isEmpty ||
        _endpoint.authority.contains('@') ||
        _endpoint.hasFragment ||
        !{
          '',
          'per_page=100',
          'per_page=100&page=1',
          'page=1&per_page=100',
        }.contains(_endpoint.query)) {
      throw const FormatException(
        'Invalid update endpoint; check configuration.',
      );
    }
    final first = await _readPages(installedVersionCode);
    if (first.pages.length > 1) {
      // Offset pagination is not a snapshot. A second bounded traversal catches
      // observable changes, but cannot rule out mutations between all reads.
      await _readPages(installedVersionCode, expected: first.pages);
    }
    return first.newest;
  }

  Future<({AvailableUpdate? newest, List<_PageSnapshot> pages})> _readPages(
    int installedVersionCode, {
    List<_PageSnapshot>? expected,
  }) async {
    AvailableUpdate? newest;
    final pages = <_PageSnapshot>[];
    var snapshotBytes = 0;
    var uri = _endpoint.query.isEmpty
        ? _endpoint.replace(query: 'per_page=$_pageSize')
        : _endpoint;
    int? advertisedLast;
    for (var page = 1; page <= _maxPages; page++) {
      final response = await _getResponse(uri);
      final decoded = jsonDecode(utf8.decode(response.bytes));
      if (decoded is! List || decoded.length > _pageSize) {
        throw const FormatException('Invalid GitHub releases response.');
      }
      for (final record in decoded) {
        final update = _parseRelease(record, installedVersionCode);
        if (update != null &&
            (newest == null || update.versionCode > newest.versionCode)) {
          newest = update;
        }
      }
      final links = _nextPage(response.link, page);
      if (links.last != null && links.last! > _maxPages) {
        throw const ReleaseHistoryTooLargeException();
      }
      if (links.last != null &&
          advertisedLast != null &&
          links.last != advertisedLast) {
        throw const FormatException(
          'GitHub releases changed during pagination; retry.',
        );
      }
      advertisedLast ??= links.last;
      if (advertisedLast != null &&
          ((page < advertisedLast && links.next == null) ||
              (page >= advertisedLast && links.next != null) ||
              page > advertisedLast)) {
        throw const FormatException(
          'Incomplete GitHub pagination; retry later.',
        );
      }
      // A stripped Link header must not hide subsequent full pages.
      final more =
          links.next ??
          (decoded.length == _pageSize && advertisedLast == null
              ? _pageUri(page + 1)
              : null);
      if (page == _maxPages && more != null) {
        throw const ReleaseHistoryTooLargeException();
      }
      final snapshot = _PageSnapshot(
        jsonEncode(decoded),
        more != null,
        links.last,
      );
      if (expected == null) {
        snapshotBytes +=
            snapshot.body.length * 2; // UTF-16 storage upper bound.
        if (snapshotBytes > _maxSnapshotBytes) {
          throw const ReleaseHistoryTooLargeException();
        }
        pages.add(snapshot);
      } else if (page > expected.length ||
          snapshot.body != expected[page - 1].body ||
          snapshot.hasMore != expected[page - 1].hasMore ||
          snapshot.last != expected[page - 1].last) {
        throw const FormatException(
          'GitHub releases changed during pagination; retry.',
        );
      }
      if (more == null) {
        if (expected != null && page != expected.length) {
          throw const FormatException(
            'GitHub releases changed during pagination; retry.',
          );
        }
        return (newest: newest, pages: pages);
      }
      uri = more;
    }
    throw const FormatException('Incomplete GitHub releases response.');
  }

  Uri _pageUri(int page) => _endpoint.replace(
    query: 'per_page=$_pageSize&page=$page',
    fragment: null,
  );

  ({Uri? next, int? last}) _nextPage(String? header, int current) {
    if (header == null) return (next: null, last: null);
    Uri? next;
    int? lastPage;
    for (final link in _parseLinkHeader(header)) {
      for (final relation in link.relations) {
        if (relation != 'next' && relation != 'last') continue;
        if (link.hasAnchor) {
          throw const FormatException(
            'Unsafe GitHub pagination link; retry later.',
          );
        }
        final target = link.target;
        final sameEndpointBase =
            '${_endpoint.scheme}://${_endpoint.authority}${_endpoint.path}?';
        final String base;
        if (target.startsWith(sameEndpointBase)) {
          base = sameEndpointBase;
        } else if (_endpoint.toString() == _defaultEndpoint &&
            target.startsWith(_numericReleaseBase)) {
          base = _numericReleaseBase;
        } else {
          throw const FormatException(
            'Unsafe GitHub pagination link; retry later.',
          );
        }
        final query = target.substring(base.length);
        final first = RegExp(
          r'^per_page=100&page=([1-9][0-9]*)$',
        ).firstMatch(query);
        final second = RegExp(
          r'^page=([1-9][0-9]*)&per_page=100$',
        ).firstMatch(query);
        final page = int.tryParse((first ?? second)?.group(1) ?? '');
        if (page == null) {
          throw const FormatException(
            'Unsafe GitHub pagination link; retry later.',
          );
        }
        if (relation == 'next') {
          if (next != null || page != current + 1) {
            throw const FormatException(
              'Invalid GitHub next page; retry later.',
            );
          }
          // Link targets are never requested directly; only their validated
          // page number is used to reconstruct a trusted endpoint URL.
          next = _pageUri(page);
        } else {
          if (lastPage != null || page < current) {
            throw const FormatException(
              'Invalid GitHub last page; retry later.',
            );
          }
          lastPage = page;
        }
      }
    }
    if ((lastPage != null && lastPage > current && next == null) ||
        (lastPage != null && lastPage == current && next != null)) {
      throw const FormatException('Incomplete GitHub pagination; retry later.');
    }
    return (next: next, last: lastPage);
  }

  Iterable<({String target, List<String> relations, bool hasAnchor})>
  _parseLinkHeader(String header) sync* {
    Never malformed() => throw const FormatException(
      'Malformed GitHub pagination link; retry later.',
    );
    if (header.isEmpty ||
        header.length > 16384 ||
        RegExp(r'[\x00-\x08\x0a-\x1f\x7f]').hasMatch(header)) {
      malformed();
    }

    final entries = <String>[];
    var start = 0;
    var quoted = false;
    var escaped = false;
    var angle = false;
    for (var i = 0; i < header.length; i++) {
      final char = header[i];
      if (quoted) {
        if (escaped) {
          escaped = false;
        } else if (char == r'\') {
          escaped = true;
        } else if (char == '"') {
          quoted = false;
        }
      } else if (angle) {
        if (char == '<') malformed();
        if (char == '>') angle = false;
      } else if (char == '"') {
        quoted = true;
      } else if (char == '<') {
        angle = true;
      } else if (char == '>') {
        malformed();
      } else if (char == ',') {
        entries.add(header.substring(start, i));
        start = i + 1;
      }
    }
    if (quoted || escaped || angle) malformed();
    entries.add(header.substring(start));

    final entryPattern = RegExp(r'^[ \t]*<([^<>\s]+)>(.*)$');
    final parameterPattern = RegExp(
      r'''[ \t]*;[ \t]*([!#$%&'*+.^_`|~0-9A-Za-z-]+)[ \t]*=[ \t]*(?:"((?:[^"\\]|\\.)*)"|([!#$%&'*+.^_`|~0-9A-Za-z-]+))[ \t]*''',
    );
    for (final entry in entries) {
      final match = entryPattern.firstMatch(entry);
      if (match == null || match.end != entry.length) malformed();
      final parameters = match.group(2)!;
      var offset = 0;
      String? rel;
      var hasAnchor = false;
      while (offset < parameters.length) {
        final param = parameterPattern.matchAsPrefix(parameters, offset);
        if (param == null) malformed();
        offset = param.end;
        final name = param.group(1)!.toLowerCase();
        final value = (param.group(2) ?? param.group(3)!).replaceAllMapped(
          RegExp(r'\\(.)'),
          (m) => m.group(1)!,
        );
        if (name == 'rel') {
          if (rel != null) malformed();
          rel = value.trim();
        }
        if (name == 'anchor') hasAnchor = true;
      }
      if (rel == null || rel.isEmpty) malformed();
      yield (
        target: match.group(1)!,
        relations: rel.toLowerCase().split(RegExp(r'[ \t]+')),
        hasAnchor: hasAnchor,
      );
    }
  }

  Future<_PageResponse> _getResponse(Uri uri) async {
    final abort = Completer<void>();
    StreamIterator<List<int>>? iterator;
    var timedOut = false;

    void cancelWithoutWaiting(Future<void> Function() cancel) {
      // Structural errors must not be masked by failed or stalled cleanup.
      unawaited(Future<void>.sync(cancel).catchError((Object _) {}));
    }

    final request =
        http.AbortableRequest('GET', uri, abortTrigger: abort.future)
          ..followRedirects = false
          ..headers['Accept'] = 'application/vnd.github+json'
          ..headers['User-Agent'] = 'MacroTracker-update-check';

    Future<_PageResponse> read() async {
      final response = await _client.send(request);
      if (timedOut) {
        // A client that cannot abort may deliver headers after the deadline.
        await response.stream.listen(null).cancel();
        throw TimeoutException('GitHub update request timed out.');
      }
      if (response.statusCode != 200) {
        // StreamIterator.cancel does not subscribe to an untouched stream.
        await response.stream.listen(null).cancel();
        throw http.ClientException(
          'GitHub update request failed (HTTP ${response.statusCode}).',
          uri,
        );
      }
      if (response.contentLength != null &&
          response.contentLength! > _maxResponseBytes) {
        cancelWithoutWaiting(() => response.stream.listen(null).cancel());
        throw const ReleaseHistoryTooLargeException();
      }
      iterator = StreamIterator(response.stream);
      var tooLarge = false;
      try {
        final bytes = BytesBuilder(copy: false);
        var length = 0;
        while (await iterator!.moveNext()) {
          final chunk = iterator!.current;
          length += chunk.length;
          if (length > _maxResponseBytes) {
            tooLarge = true;
            throw const ReleaseHistoryTooLargeException();
          }
          bytes.add(chunk);
        }
        return _PageResponse(bytes.takeBytes(), response.headers['link']);
      } finally {
        if (tooLarge) {
          cancelWithoutWaiting(iterator!.cancel);
        } else {
          await iterator!.cancel();
        }
      }
    }

    return read().timeout(
      _timeout,
      onTimeout: () {
        timedOut = true;
        abort.complete();
        final active = iterator;
        if (active != null) {
          unawaited(active.cancel().catchError((Object _) {}));
        }
        throw TimeoutException('GitHub update request timed out.', _timeout);
      },
    );
  }

  AvailableUpdate? _parseRelease(Object? record, int installedVersionCode) {
    if (record is! Map || record['tag_name'] is! String) {
      throw const FormatException(
        'Incomplete GitHub release record; retry later.',
      );
    }
    final tag = record['tag_name'] as String;
    if (!tag.startsWith('android-update-') || record['draft'] == true) {
      return null;
    }
    Never invalidRelease() => throw const FormatException(
      'Android update release metadata is invalid; check the GitHub release and retry.',
    );
    final match = _tagPattern.firstMatch(tag);
    if (match == null || match.end != tag.length) invalidRelease();
    final code = int.tryParse(match.group(1)!);
    if (code == null || code > 2100000000) invalidRelease();
    if (code <= installedVersionCode) return null;

    if (record['draft'] != false) invalidRelease();
    final published = record['published_at'];
    if (published is! String || DateTime.tryParse(published) == null) {
      invalidRelease();
    }
    final assets = record['assets'];
    if (assets is! List) invalidRelease();
    final matching = assets.where((a) => a is Map && a['name'] == _assetName);
    if (matching.length != 1) invalidRelease();
    final asset = matching.single as Map;
    if (asset['state'] != 'uploaded') invalidRelease();
    final size = asset['size'];
    if (size is! int || size <= 0 || size > _maxAssetBytes) invalidRelease();
    final digest = asset['digest'];
    if (digest is! String ||
        digest.length != 71 ||
        !_digestPattern.hasMatch(digest)) {
      invalidRelease();
    }
    final url = asset['browser_download_url'];
    final expected =
        'https://github.com/kingkoolaid96/MacroTracker/releases/download/'
        '$tag/$_assetName';
    // Compare the original string, not a normalized URI: no alternate host,
    // port, credentials, escaping, dot segments, query or fragment is allowed.
    if (url != expected) invalidRelease();
    return AvailableUpdate(
      versionCode: code,
      downloadUrl: Uri.parse(expected),
      sha256: digest.substring(7).toLowerCase(),
      sizeBytes: size,
    );
  }
}

class _PageSnapshot {
  const _PageSnapshot(this.body, this.hasMore, this.last);

  final String body;
  final bool hasMore;
  final int? last;
}

class _PageResponse {
  const _PageResponse(this.bytes, this.link);

  final List<int> bytes;
  final String? link;
}
