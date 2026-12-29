import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../../l10n/l10n.dart';
import '../../models/iptv/iptv_models.dart';
import '../../models/iptv/m3u_models.dart';
import 'hardcoded_channels.dart';
import 'iptv_network.dart';
import 'iptv_settings.dart';
import 'iptv_storage.dart';
import 'm3u_parser.dart';
import 'm3u_store.dart';

enum IptvView {
  home,
  channelsHub,
  channelResults,
  portalList,
  sectionPick,
  browser,
  episodeList,
  m3uPlaylists,
}

/// Central controller for the IPTV system.
class IptvController extends ChangeNotifier {
  static final IptvController instance = IptvController._();
  IptvController._();
  factory IptvController() => instance;

  IptvView view = IptvView.home;

  // ── Portal-list state ──
  String statusText = '';
  List<VerifiedPortal> verified = const [];

  List<VerifiedPortal> get manualVerified =>
      verified.where((v) => v.portal.source == 'Manual').toList();

  final Set<String> _verifiedKeys = {};

  final Set<String> _favoritePortals = {};
  bool isFavoritePortal(String key) => _favoritePortals.contains(key);

  // Manual edit
  bool editMode = false;
  final Set<String> selected = {};
  bool showAddDialog = false;
  bool isAdding = false;
  String? addError;

  // ── Browsing state ──
  VerifiedPortal? activePortal;
  IptvSection? activeSection;
  IptvStream? activeSeries;

  bool isLoading = false;
  List<IptvCategory> categories = const [];
  List<IptvStream> browserAllStreams = const [];
  List<IptvEpisode> episodes = const [];
  String? error;

  String? browserSelectedCategoryId;
  String browserSearch = '';

  // ── Live alive checking ──
  bool liveOnly = false;
  Set<String> aliveStreamIds = const {};
  bool isVerifyingAlive = false;
  int aliveChecked = 0;
  int aliveTotal = 0;
  int aliveCount = 0;
  int? aliveCheckedAt;
  bool _aliveCancel = false;

  // ── EPG cache ──
  final Map<String, Future<List<EpgEntry>>> _epgCache = {};

  Future<List<EpgEntry>> epgFor(IptvStream s) {
    final p = activePortal;
    if (p == null || s.kind != 'live' || s.streamId.isEmpty) {
      return Future.value(const []);
    }
    return _epgCache.putIfAbsent(
      s.streamId,
      () => IptvClient.shortEpg(p.portal, s.streamId, limit: 2),
    );
  }

  final Map<String, Future<List<EpgEntry>>> _hitEpgCache = {};

  Future<List<EpgEntry>> epgForHit(ChannelHit h) {
    if (h.stream.kind != 'live' || h.stream.streamId.isEmpty) {
      return Future.value(const []);
    }
    final key = '${h.portal.key}|${h.stream.streamId}';
    return _hitEpgCache.putIfAbsent(
      key,
      () => IptvClient.shortEpg(h.portal.portal, h.stream.streamId, limit: 2),
    );
  }

  // ── Channels Hub ──
  HardcodedChannel? activeHardcoded;
  String channelStatus = '';
  bool channelIsRunning = false;
  List<ChannelHit> channelResults = const [];
  bool _channelCancel = false;
  int _channelScanToken = 0;

  final Map<String, Set<String>> _favoriteHits = {};
  bool isFavoriteHit(String channelId, ChannelHit h) =>
      _favoriteHits[channelId]?.contains(h.streamUrl) ?? false;


  // ── M3U Playlists ──
  List<M3uPlaylist> m3uPlaylists = const [];
  M3uPlaylist? activeM3uPlaylist;
  bool isM3uLoading = false;

  // ── Init ──
  bool _initialized = false;

  /// The playlists a fresh install starts with, so Live TV is not empty
  /// before any portal is added. Public for the test that pins the exact
  /// URLs -- a typo here is a dead default nobody notices until a user
  /// reports an empty shelf.
  static const defaultPlaylists = {
    'All Languages': 'https://iptv-org.github.io/iptv/index.language.m3u',
    'English': 'https://iptv-org.github.io/iptv/languages/eng.m3u',
    'Español': 'https://iptv-org.github.io/iptv/languages/spa.m3u',
    'España': 'https://iptv-org.github.io/iptv/raw/es.m3u',
    'Sports': 'https://iptv-org.github.io/iptv/categories/sports.m3u',
    'News': 'https://iptv-org.github.io/iptv/categories/news.m3u',
  };

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    final stored = await IptvStore.load();
    _favoritePortals
      ..clear()
      ..addAll(await IptvStore.loadFavorites());
    verified = _sortFavoritesFirst(stored);
    _verifiedKeys
      ..clear()
      ..addAll(stored.map((v) => v.credKey));

    m3uPlaylists = await M3uStore.loadAll();

    // The bundled playlists, in the background: six fetches must not hold
    // up startup, and the flag is what keeps a deleted default deleted.
    unawaited(_seedDefaultPlaylists().then((_) => refillEmptyPlaylists()));

    notifyListeners();
  }

  /// Fetches each bundled playlist missing from the shelf. Skips what is
  /// already there by URL rather than by name, so a renamed default is not
  /// fetched twice. A failure anywhere leaves the flag unset and retries
  /// next launch; a deleted default stays deleted because the flag is set.
  Future<void> _seedDefaultPlaylists() async {
    // Settings initializes beside this controller with no ordering
    // between the two, so the flag is read after ensuring it is loaded.
    await IptvSettings.initialize();
    if (IptvSettings.defaultPlaylistsSeeded) return;
    var ok = true;
    for (final entry in defaultPlaylists.entries) {
      if (m3uPlaylists.any((p) => p.sourceUrl == entry.value)) continue;
      try {
        await addM3uFromUrl(entry.key, entry.value);
      } catch (_) {
        // One dead list must not take the other five with it; the unset
        // flag retries everything next launch.
        ok = false;
      }
    }
    if (ok) await IptvSettings.setDefaultPlaylistsSeeded();
  }

  /// Downloads again the playlists that came back without their channels: a
  /// restored profile carries each one's address, not its contents.
  @visibleForTesting
  Future<void> refillEmptyPlaylists() async {
    for (final playlist in m3uPlaylists) {
      final url = playlist.sourceUrl;
      if (url == null || playlist.channels.isNotEmpty) continue;
      try {
        final channels = await M3uFetcher.fetchAndParse(url);
        m3uPlaylists = [
          for (final p in m3uPlaylists)
            p.id == playlist.id ? p.copyWith(channels: channels) : p,
        ];
        await M3uStore.saveAll(m3uPlaylists);
        notifyListeners();
      } catch (e) {
        // Offline, or the list is gone. It stays on the shelf, empty, and is
        // tried again on the next launch.
        debugPrint('[IptvController] ${playlist.name} not refilled: $e');
      }
    }
  }

  List<VerifiedPortal> _sortFavoritesFirst(List<VerifiedPortal> list) {
    final favs = <VerifiedPortal>[];
    final rest = <VerifiedPortal>[];
    for (final v in list) {
      if (_favoritePortals.contains(v.key)) {
        favs.add(v);
      } else {
        rest.add(v);
      }
    }
    return [...favs, ...rest];
  }

  List<ChannelHit> _sortHitsFavoritesFirst(
      String channelId, List<ChannelHit> list) {
    final favs = _favoriteHits[channelId] ?? const <String>{};
    if (favs.isEmpty) return list;
    final f = <ChannelHit>[];
    final r = <ChannelHit>[];
    for (final h in list) {
      if (favs.contains(h.streamUrl)) {
        f.add(h);
      } else {
        r.add(h);
      }
    }
    return [...f, ...r];
  }

  Future<void> toggleFavoritePortal(String key) async {
    if (_favoritePortals.contains(key)) {
      _favoritePortals.remove(key);
    } else {
      _favoritePortals.add(key);
    }
    verified = _sortFavoritesFirst(verified);
    await IptvStore.saveFavorites(_favoritePortals);
    notifyListeners();
  }

  Future<void> toggleFavoriteHit(ChannelHit h) async {
    final ch = activeHardcoded;
    if (ch == null) return;
    final set = _favoriteHits.putIfAbsent(ch.id, () => <String>{});
    if (set.contains(h.streamUrl)) {
      set.remove(h.streamUrl);
    } else {
      set.add(h.streamUrl);
    }
    channelResults = _sortHitsFavoritesFirst(ch.id, channelResults);
    await IptvChannelFavoritesStore.save(ch.id, set);
    notifyListeners();
  }

  // ────────────────────────────────────────────────────────────────────────
  // Portal-list actions
  // ────────────────────────────────────────────────────────────────────────
  Future<void> runVerification() async {
    final manual = manualVerified;
    if (manual.isEmpty) return;
    statusText = currentL10n.iptvAccountsChecking;
    notifyListeners();
    final answers = await Future.wait(
      manual.map((v) => IptvClient.verifyOrNull(v.portal)),
    );
    final fresh = {
      for (final (i, answer) in answers.indexed)
        if (answer != null) manual[i].key: answer,
    };
    // An account that did not answer is kept as it was. No answer is also what
    // being offline looks like, and dropping it threw away a login the user
    // had typed in. Read from [verified] now, not from before the requests, so
    // one deleted meanwhile stays deleted.
    verified = _sortFavoritesFirst(
      [for (final v in verified) fresh[v.key] ?? v],
    );
    await IptvStore.save(verified);
    statusText = currentL10n.iptvAccountsAlive(fresh.length);
    notifyListeners();
  }

  // ────────────────────────────────────────────────────────────────────────
  // Edit / delete portals
  // ────────────────────────────────────────────────────────────────────────
  void toggleEditMode() {
    editMode = !editMode;
    if (!editMode) selected.clear();
    notifyListeners();
  }

  void toggleSelect(String key) {
    if (selected.contains(key)) {
      selected.remove(key);
    } else {
      selected.add(key);
    }
    notifyListeners();
  }

  void selectAllPortals() {
    selected.clear();
    selected.addAll(verified.map((v) => v.key));
    notifyListeners();
  }

  void deselectAllPortals() {
    selected.clear();
    notifyListeners();
  }

  Future<void> deleteAllPortals() async {
    verified = const [];
    _verifiedKeys.clear();
    selected.clear();
    editMode = false;
    await IptvStore.save(verified);
    notifyListeners();
  }

  Future<void> deletePortalsByKeys(Set<String> keys) async {
    if (keys.isEmpty) return;
    final keep = verified.where((v) => !keys.contains(v.key)).toList();
    verified = keep;
    _verifiedKeys
      ..clear()
      ..addAll(keep.map((v) => v.credKey));
    selected.removeWhere((k) => keys.contains(k));
    await IptvStore.save(keep);
    notifyListeners();
  }

  Future<void> removeChannelHits(String channelId, Set<String> streamUrls) async {
    channelResults = channelResults.where((h) => !streamUrls.contains(h.streamUrl)).toList();
    await _saveChannelHits(channelId, channelResults);
    notifyListeners();
  }

  Future<void> removeAllChannelHits(String channelId) async {
    channelResults = const [];
    await _saveChannelHits(channelId, const []);
    notifyListeners();
  }

  Future<void> deleteAllM3uPlaylists() async {
    m3uPlaylists = const [];
    await M3uStore.saveAll(m3uPlaylists);
    notifyListeners();
  }

  // ────────────────────────────────────────────────────────────────────────
  // Add manual portal
  // ────────────────────────────────────────────────────────────────────────
  Future<bool> addManual({
    required String url,
    required String username,
    required String password,
  }) async {
    final cleanUrl = normalizeUrl(url);
    if (cleanUrl.isEmpty || username.isEmpty || password.isEmpty) {
      addError = currentL10n.iptvAddMissing;
      notifyListeners();
      return false;
    }
    isAdding = true;
    addError = null;
    notifyListeners();
    final p = IptvPortal(
      url: cleanUrl,
      username: username.trim(),
      password: password.trim(),
      source: 'Manual',
    );
    if (_verifiedKeys.contains(p.credKey)) {
      addError = currentL10n.iptvAddDuplicate;
      isAdding = false;
      notifyListeners();
      return false;
    }
    final v = await IptvClient.verifyOrNull(p);
    isAdding = false;
    if (v == null) {
      addError = currentL10n.iptvAddFailed;
      notifyListeners();
      return false;
    }
    verified = _sortFavoritesFirst([v, ...verified]);
    _verifiedKeys.add(v.credKey);
    await IptvStore.save(verified);
    notifyListeners();
    return true;
  }

  String normalizeUrl(String raw) {
    var s = raw.trim();
    if (s.isEmpty) return '';
    if (!s.startsWith('http://') && !s.startsWith('https://')) {
      s = 'http://$s';
    }
    while (s.endsWith('/')) {
      s = s.substring(0, s.length - 1);
    }
    return s;
  }

  // ────────────────────────────────────────────────────────────────────────
  // Bulk import from JSON
  // ────────────────────────────────────────────────────────────────────────
  bool isImporting = false;

  Future<({int added, int skipped, int failed, String? error})>
      importFromJsonString(String contents) async {
    if (isImporting) {
      return (added: 0, skipped: 0, failed: 0, error: 'Already importing.');
    }
    List<IptvPortal> candidates = [];
    try {
      final decoded = json.decode(contents);
      List<dynamic> raw;
      if (decoded is Map<String, dynamic>) {
        final p = decoded['portals'];
        if (p is List) {
          raw = p;
        } else {
          return (
            added: 0,
            skipped: 0,
            failed: 0,
            error: 'JSON missing "portals" array.'
          );
        }
      } else if (decoded is List) {
        raw = decoded;
      } else {
        return (
          added: 0,
          skipped: 0,
          failed: 0,
          error: 'Unsupported JSON shape.'
        );
      }
      for (final e in raw) {
        if (e is! Map) continue;
        final url = normalizeUrl(e['url']?.toString() ?? '');
        final user = e['username']?.toString() ?? '';
        final pass = e['password']?.toString() ?? '';
        if (url.isEmpty || user.isEmpty || pass.isEmpty) continue;
        candidates.add(IptvPortal(
          url: url,
          username: user,
          password: pass,
          source: 'Manual',
        ));
      }
    } catch (e) {
      return (added: 0, skipped: 0, failed: 0, error: 'Invalid JSON: $e');
    }

    if (candidates.isEmpty) {
      return (
        added: 0,
        skipped: 0,
        failed: 0,
        error: 'No portal entries found.'
      );
    }

    isImporting = true;
    statusText = 'Importing 0 / ${candidates.length}…';
    notifyListeners();

    int added = 0, skipped = 0, failed = 0, done = 0;
    final newAlive = <VerifiedPortal>[];
    final seenInBatch = <String>{};

    const concurrency = 8;
    var idx = 0;

    Future<void> worker() async {
      while (idx < candidates.length) {
        final i = idx++;
        final p = candidates[i];
        if (_verifiedKeys.contains(p.credKey) || !seenInBatch.add(p.credKey)) {
          skipped++;
        } else {
          final v = await IptvClient.verifyOrNull(p);
          if (v == null) {
            failed++;
          } else {
            final manualV = VerifiedPortal(
              portal: IptvPortal(
                url: v.portal.url,
                username: v.portal.username,
                password: v.portal.password,
                source: 'Manual',
              ),
              name: v.name,
              expiry: v.expiry,
              maxConnections: v.maxConnections,
              activeConnections: v.activeConnections,
            );
            newAlive.add(manualV);
            _verifiedKeys.add(manualV.credKey);
            added++;
          }
        }
        done++;
        statusText = 'Importing $done / ${candidates.length}…';
        notifyListeners();
      }
    }

    await Future.wait(List.generate(concurrency, (_) => worker()));

    if (newAlive.isNotEmpty) {
      verified = _sortFavoritesFirst([...newAlive, ...verified]);
      await IptvStore.save(verified);
    }

    isImporting = false;
    statusText = 'Imported $added · skipped $skipped · failed $failed';
    notifyListeners();
    return (added: added, skipped: skipped, failed: failed, error: null);
  }

  // ────────────────────────────────────────────────────────────────────────
  // M3U Playlist Management
  // ────────────────────────────────────────────────────────────────────────
  Future<void> addM3uFromUrl(String name, String url) async {
    isM3uLoading = true;
    notifyListeners();
    try {
      final channels = await M3uFetcher.fetchAndParse(url);
      final pl = M3uPlaylist(
        id: M3uStore.newId(),
        name: name.trim().isEmpty ? 'Playlist' : name.trim(),
        sourceUrl: url,
        addedAt: DateTime.now().millisecondsSinceEpoch,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
        channels: channels,
      );
      m3uPlaylists = [...m3uPlaylists, pl];
      await M3uStore.saveAll(m3uPlaylists);
    } finally {
      isM3uLoading = false;
      notifyListeners();
    }
  }

  Future<void> addM3uFromContent(String name, String content) async {
    isM3uLoading = true;
    notifyListeners();
    try {
      final channels = M3uParser.parse(content);
      final pl = M3uPlaylist(
        id: M3uStore.newId(),
        name: name.trim().isEmpty ? 'Uploaded Playlist' : name.trim(),
        sourceUrl: null,
        addedAt: DateTime.now().millisecondsSinceEpoch,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
        channels: channels,
      );
      m3uPlaylists = [...m3uPlaylists, pl];
      await M3uStore.saveAll(m3uPlaylists);
    } finally {
      isM3uLoading = false;
      notifyListeners();
    }
  }

  Future<void> deleteM3uPlaylist(String id) async {
    m3uPlaylists = m3uPlaylists.where((p) => p.id != id).toList();
    await M3uStore.saveAll(m3uPlaylists);
    notifyListeners();
  }

  // ────────────────────────────────────────────────────────────────────────
  // Hardcoded Channels Scan & Stream Discovery
  // ────────────────────────────────────────────────────────────────────────
  void stopChannelSearch() {
    _channelCancel = true;
    _channelScanToken++;
    channelIsRunning = false;
    channelStatus = currentL10n.iptvScanStopped;
    notifyListeners();
  }

  Future<void> openHardcodedChannel(HardcodedChannel ch) async {
    // 1. Immediately abort any prior search
    _channelCancel = true;
    final token = ++_channelScanToken;
    channelIsRunning = false;
    activeHardcoded = ch;
    view = IptvView.channelResults;
    channelResults = const [];
    channelStatus = '';
    notifyListeners();

    // 2. Load stored results for this specific channel
    final stored = await IptvChannelResultsStore.load(ch.id);
    if (_channelScanToken != token || activeHardcoded?.id != ch.id) return;

    final favs = await IptvChannelFavoritesStore.load(ch.id);
    if (_channelScanToken != token || activeHardcoded?.id != ch.id) return;
    _favoriteHits[ch.id] = favs;

    // Filter stored hits with HardcodedChannels.matches so any contaminated cache is cleaned
    final validStored = stored
        .where((h) => HardcodedChannels.matches(h.streamName, ch.keywords, ch.exclude))
        .toList();

    if (validStored.length != stored.length) {
      await IptvChannelResultsStore.save(ch.id, validStored);
    }

    channelResults = _sortHitsFavoritesFirst(
      ch.id,
      validStored
          .map((h) => ChannelHit(
                portal: VerifiedPortal(
                  portal: IptvPortal(
                    url: h.portalUrl,
                    username: h.portalUser,
                    password: h.portalPass,
                    source: 'Saved',
                  ),
                  name: h.portalName,
                  expiry: '',
                  maxConnections: '1',
                  activeConnections: '0',
                ),
                stream: IptvStream(
                  streamId: h.streamId,
                  name: h.streamName,
                  icon: h.streamIcon,
                  categoryId: h.streamCategoryId,
                  containerExt: h.streamContainerExt,
                  kind: h.streamKind,
                ),
                streamUrl: h.streamUrl,
              ))
          .toList(),
    );
    notifyListeners();

    if (channelResults.isEmpty) {
      await runChannelScan(ch);
    }
  }

  Future<void> getMoreChannels() async {
    final ch = activeHardcoded;
    if (ch == null) return;
    await runChannelScan(ch);
  }

  /// Looks for [ch] in what the user has added: their M3U playlists and their
  /// own Xtream accounts. Nothing is searched for beyond those.
  Future<void> runChannelScan(HardcodedChannel ch) async {
    _channelCancel = false;
    final token = ++_channelScanToken;
    bool isStale() =>
        _channelCancel ||
        _channelScanToken != token ||
        activeHardcoded?.id != ch.id;

    channelIsRunning = true;
    channelStatus = currentL10n.iptvScanSearching;
    notifyListeners();

    final perAccount = await Future.wait(verified.map((vp) async {
      try {
        final streams =
            await IptvClient.streams(vp.portal, IptvSection.live, '');
        return [
          for (final s in streams)
            if (HardcodedChannels.matches(s.name, ch.keywords, ch.exclude))
              _Candidate(
                portal: vp,
                stream: s,
                url: IptvClient.streamUrl(vp.portal, s),
              ),
        ];
      } catch (e) {
        debugPrint('[IptvController] ${vp.name} did not answer: $e');
        return const <_Candidate>[];
      }
    }));
    if (isStale()) return;

    final seen = channelResults.map((h) => h.streamUrl).toSet();
    final newCandidates = [
      ..._playlistCandidates(ch),
      ...perAccount.expand((list) => list),
    ].where((c) => c.url.isNotEmpty && seen.add(c.url)).toList();

    if (newCandidates.isEmpty) {
      channelIsRunning = false;
      channelStatus = channelResults.isEmpty
          ? currentL10n.iptvScanNotFound
          : currentL10n.iptvScanNoNew;
      notifyListeners();
      return;
    }

    final byUrl = {for (final c in newCandidates) c.url: c};
    channelStatus = currentL10n.iptvScanChecking(0, newCandidates.length);
    notifyListeners();

    await IptvAliveChecker.launchCheck(
      streams: newCandidates.map((c) => MapEntry(c.url, c.url)).toList(),
      isCancelled: () => _channelCancel || _channelScanToken != token || activeHardcoded?.id != ch.id,
      onResult: (id, alive) async {
        if (!alive) return;
        if (_channelCancel || _channelScanToken != token || activeHardcoded?.id != ch.id) return;
        final c = byUrl[id];
        if (c == null) return;
        if (channelResults.any((h) => h.streamUrl == c.url)) return;
        final hit = ChannelHit(portal: c.portal, stream: c.stream, streamUrl: c.url);
        channelResults =
            _sortHitsFavoritesFirst(ch.id, [...channelResults, hit]);
        await _saveChannelHits(ch.id, channelResults);
        notifyListeners();
      },
      onProgress: (p) async {
        if (_channelCancel || _channelScanToken != token || activeHardcoded?.id != ch.id) return;
        channelStatus = currentL10n.iptvScanChecking(p.checked, p.total);
        notifyListeners();
      },
      onDone: () async {
        if (_channelCancel || _channelScanToken != token || activeHardcoded?.id != ch.id) return;
        channelIsRunning = false;
        channelStatus = channelResults.isEmpty
            ? currentL10n.iptvScanNoneAlive(ch.name)
            : currentL10n.iptvScanReady(channelResults.length);
        notifyListeners();
      },
    );
  }

  Iterable<_Candidate> _playlistCandidates(HardcodedChannel ch) sync* {
    for (final playlist in m3uPlaylists) {
      // A playlist is not an account, but a hit is filed under one, so the
      // playlist stands in for it. The empty stream id keeps EPG lookups off.
      final portal = VerifiedPortal(
        portal: IptvPortal(
          url: playlist.sourceUrl ?? '',
          username: '',
          password: '',
          source: 'M3U',
        ),
        name: playlist.name,
        expiry: '',
        maxConnections: '1',
        activeConnections: '0',
      );
      for (final c in playlist.channels) {
        if (!HardcodedChannels.matches(c.name, ch.keywords, ch.exclude)) {
          continue;
        }
        yield _Candidate(
          portal: portal,
          stream: IptvStream(
            streamId: '',
            name: c.name,
            icon: c.logo,
            categoryId: c.group,
            containerExt: '',
            kind: 'live',
          ),
          url: c.url,
        );
      }
    }
  }

  Future<void> _saveChannelHits(String channelId, List<ChannelHit> hits) async {
    final stored = hits
        .map((h) => StoredHit(
              portalUrl: h.portal.portal.url,
              portalUser: h.portal.portal.username,
              portalPass: h.portal.portal.password,
              portalName: h.portal.name,
              streamId: h.stream.streamId,
              streamName: h.stream.name,
              streamIcon: h.stream.icon,
              streamCategoryId: h.stream.categoryId,
              streamContainerExt: h.stream.containerExt,
              streamKind: h.stream.kind,
              streamUrl: h.streamUrl,
            ))
        .toList();
    await IptvChannelResultsStore.save(channelId, stored);
  }

  // ────────────────────────────────────────────────────────────────────────
  // Portal Browser
  // ────────────────────────────────────────────────────────────────────────
  Future<void> openSection(VerifiedPortal p, IptvSection section) async {
    activePortal = p;
    activeSection = section;
    view = IptvView.browser;
    isLoading = true;
    error = null;
    categories = const [];
    browserAllStreams = const [];
    browserSelectedCategoryId = null;
    browserSearch = '';
    aliveStreamIds = const {};
    aliveCheckedAt = null;
    _epgCache.clear();
    notifyListeners();
    try {
      final cats = await IptvClient.categories(p.portal, section);
      final streams = await IptvClient.streams(p.portal, section, '');
      categories = [const IptvCategory(id: '', name: 'All'), ...cats];
      browserAllStreams = streams;
      browserSelectedCategoryId = cats.isNotEmpty ? cats.first.id : '';

      if (section == IptvSection.live) {
        final key = IptvAliveStore.portalKey(p.portal);
        liveOnly = await IptvAliveStore.loadLiveOnly(key);
        final snap = await IptvAliveStore.load(key);
        if (snap != null) {
          aliveStreamIds = snap.aliveIds;
          aliveCheckedAt = snap.checkedAt;
        }
      } else {
        liveOnly = false;
      }
    } catch (e) {
      error = '$e';
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  void selectBrowserCategory(String id) {
    browserSelectedCategoryId = id;
    notifyListeners();
  }

  void setBrowserSearch(String q) {
    browserSearch = q;
    notifyListeners();
  }

  Future<void> startAliveCheck({bool force = false}) async {
    final p = activePortal;
    final section = activeSection;
    if (p == null || section != IptvSection.live) return;
    if (isVerifyingAlive) return;
    if (!force && aliveCheckedAt != null) return;

    final pkey = IptvAliveStore.portalKey(p.portal);
    final entries = browserAllStreams
        .map((s) => MapEntry(s.streamId, IptvClient.streamUrl(p.portal, s)))
        .toList();
    if (entries.isEmpty) return;

    isVerifyingAlive = true;
    aliveChecked = 0;
    aliveTotal = entries.length;
    aliveCount = 0;
    final aliveSet = <String>{};
    _aliveCancel = false;
    notifyListeners();

    await IptvAliveChecker.launchCheck(
      streams: entries,
      onResult: (id, alive) async {
        if (alive) aliveSet.add(id);
      },
      onProgress: (prog) async {
        aliveChecked = prog.checked;
        aliveTotal = prog.total;
        aliveCount = prog.alive;
        notifyListeners();
      },
      onDone: () async {
        aliveStreamIds = aliveSet;
        aliveCheckedAt = DateTime.now().millisecondsSinceEpoch;
        await IptvAliveStore.save(
          pkey,
          AliveSnapshot(
            checkedAt: aliveCheckedAt!,
            aliveIds: aliveSet,
          ),
        );
        isVerifyingAlive = false;
        notifyListeners();
      },
      isCancelled: () => _aliveCancel,
    );
  }

  void stopAliveCheck() {
    _aliveCancel = true;
    isVerifyingAlive = false;
    notifyListeners();
  }

  void back() {
    switch (view) {
      case IptvView.home:
        break;
      case IptvView.channelsHub:
      case IptvView.portalList:
      case IptvView.m3uPlaylists:
        view = IptvView.home;
        break;
      case IptvView.channelResults:
        stopChannelSearch();
        view = IptvView.home;
        activeHardcoded = null;
        channelResults = const [];
        channelStatus = '';
        break;
      case IptvView.sectionPick:
        view = IptvView.portalList;
        activePortal = null;
        break;
      case IptvView.browser:
        view = IptvView.sectionPick;
        activeSection = null;
        stopAliveCheck();
        break;
      case IptvView.episodeList:
        view = IptvView.browser;
        activeSeries = null;
        episodes = const [];
        break;
    }
    notifyListeners();
  }
}

class _Candidate {
  final VerifiedPortal portal;
  final IptvStream stream;
  final String url;
  const _Candidate({
    required this.portal,
    required this.stream,
    required this.url,
  });
}
