#include "backend.h"

#include <QClipboard>
#include <QDesktopServices>
#include <QGuiApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMetaObject>
#include <QUrl>
#include <thread>

#ifdef Q_OS_WIN
#include <QTcpSocket>
#else
#include <QLocalSocket>
#endif

namespace {
#ifndef Q_OS_WIN
QString socketPath() {
    QString r = qEnvironmentVariable("XDG_RUNTIME_DIR");
    return (r.isEmpty() ? QStringLiteral("/tmp") : r) + QStringLiteral("/glassmusic.sock");
}
#endif
} // namespace

MusicBackend::MusicBackend(bool mockMode, const QString &initialView, bool mini, QObject *parent)
    : QObject(parent), m_mockMode(mockMode), m_activeView(initialView), m_miniMode(mini) {
    if (m_activeView == QStringLiteral("lyrics")) {
        m_activeView = QStringLiteral("now");
        m_lyricsOpen = true;
    } else if (m_activeView == QStringLiteral("queue_drawer")) {
        m_activeView = QStringLiteral("now");
        m_queueOpen = true;
    }

    m_statusClearTimer.setSingleShot(true);
    m_statusClearTimer.setInterval(3800);
    connect(&m_statusClearTimer, &QTimer::timeout, this, [this]() {
        if (!m_statusMessage.isEmpty()) {
            m_statusMessage.clear();
            emit statusChanged();
        }
    });

    m_sleepTimer.setInterval(1000);
    connect(&m_sleepTimer, &QTimer::timeout, this, [this]() {
        if (m_sleepRemainingSecs <= 0) {
            m_sleepTimer.stop();
            return;
        }
        --m_sleepRemainingSecs;
        emit sleepChanged();
        if (m_sleepRemainingSecs == 0) {
            m_sleepTimer.stop();
            m_sleepTimerMins = 0;
            emit sleepChanged();
            setStatus(QStringLiteral("Sleep timer ended — paused playback"));
            if (!m_mockMode) {
                request({{QStringLiteral("cmd"), QStringLiteral("pause")}});
            }
            m_playing = false;
            emit stateChanged();
        }
    });

    if (m_mockMode) {
        loadMockData();
        return;
    }

    refreshState();
    m_pollTimer.setInterval(1500);
    connect(&m_pollTimer, &QTimer::timeout, this, &MusicBackend::refreshState);
    m_pollTimer.start();

    // Wall-clock anchored 33ms (~30fps) tick so lyrics never drift behind audio on Windows coarse timers
    m_tickTimer.setTimerType(Qt::PreciseTimer);
    m_tickTimer.setInterval(33);
    connect(&m_tickTimer, &QTimer::timeout, this, [this]() {
        if (m_playing && m_durationMs > 0 && m_posClock.isValid()) {
            const int nextPos = qBound(0, m_posAnchorMs + static_cast<int>(m_posClock.elapsed()), m_durationMs);
            if (nextPos != m_positionMs) {
                m_positionMs = nextPos;
                emit progressChanged();
            }
        }
    });
    m_tickTimer.start();
}

void MusicBackend::loadMockData() {
    m_daemonConnected = true;
    m_spotifyConnected = true;
    m_clientId = QStringLiteral("demo-client-id-preview");
    m_source = QStringLiteral("soloist");
    m_active = true;
    m_playing = true;
    m_trackId = QStringLiteral("track1");
    m_trackUri = QStringLiteral("spotify:track:track1");
    m_title = QStringLiteral("Midnight City");
    m_artist = QStringLiteral("M83");
    m_album = QStringLiteral("Hurry Up, We're Dreaming");
    m_durationMs = 243000;
    m_positionMs = 112000;
    m_volume = 74;
    m_shuffle = true;
    m_repeatMode = QStringLiteral("context");
    m_liked = true;
    m_deviceName = QStringLiteral("Soloist · Local");
    m_deviceType = QStringLiteral("Computer");
    m_qualityLabel = QStringLiteral("Lossless · 24-bit FLAC");
    m_expiryDays = 5;
    m_normalizationMode = QStringLiteral("auto");

    m_playlists = QVariantList{
        QVariantMap{{QStringLiteral("id"), QStringLiteral("p1")}, {QStringLiteral("name"), QStringLiteral("Late Night Coding")}, {QStringLiteral("total"), 42}, {QStringLiteral("uri"), QStringLiteral("spotify:playlist:1")}},
        QVariantMap{{QStringLiteral("id"), QStringLiteral("p2")}, {QStringLiteral("name"), QStringLiteral("Synthwave & Focus")}, {QStringLiteral("total"), 28}, {QStringLiteral("uri"), QStringLiteral("spotify:playlist:2")}},
        QVariantMap{{QStringLiteral("id"), QStringLiteral("p3")}, {QStringLiteral("name"), QStringLiteral("Hi-Fi Test Tracks")}, {QStringLiteral("total"), 19}, {QStringLiteral("uri"), QStringLiteral("spotify:playlist:3")}},
        QVariantMap{{QStringLiteral("id"), QStringLiteral("p4")}, {QStringLiteral("name"), QStringLiteral("Gym Tempo")}, {QStringLiteral("total"), 54}, {QStringLiteral("uri"), QStringLiteral("spotify:playlist:4")}},
    };

    const QVariantList sampleTracks = {
        QVariantMap{{QStringLiteral("id"), QStringLiteral("t1")}, {QStringLiteral("uri"), QStringLiteral("spotify:track:1")}, {QStringLiteral("title"), QStringLiteral("Midnight City")}, {QStringLiteral("artist"), QStringLiteral("M83")}, {QStringLiteral("album"), QStringLiteral("Hurry Up, We're Dreaming")}, {QStringLiteral("duration_ms"), 243000}},
        QVariantMap{{QStringLiteral("id"), QStringLiteral("t2")}, {QStringLiteral("uri"), QStringLiteral("spotify:track:2")}, {QStringLiteral("title"), QStringLiteral("Nightcall")}, {QStringLiteral("artist"), QStringLiteral("Kavinsky")}, {QStringLiteral("album"), QStringLiteral("OutRun")}, {QStringLiteral("duration_ms"), 258000}},
        QVariantMap{{QStringLiteral("id"), QStringLiteral("t3")}, {QStringLiteral("uri"), QStringLiteral("spotify:track:3")}, {QStringLiteral("title"), QStringLiteral("Resonance")}, {QStringLiteral("artist"), QStringLiteral("HOME")}, {QStringLiteral("album"), QStringLiteral("Odyssey")}, {QStringLiteral("duration_ms"), 212000}},
        QVariantMap{{QStringLiteral("id"), QStringLiteral("t4")}, {QStringLiteral("uri"), QStringLiteral("spotify:track:4")}, {QStringLiteral("title"), QStringLiteral("Veridis Quo")}, {QStringLiteral("artist"), QStringLiteral("Daft Punk")}, {QStringLiteral("album"), QStringLiteral("Discovery")}, {QStringLiteral("duration_ms"), 345000}},
        QVariantMap{{QStringLiteral("id"), QStringLiteral("t5")}, {QStringLiteral("uri"), QStringLiteral("spotify:track:5")}, {QStringLiteral("title"), QStringLiteral("Genesis")}, {QStringLiteral("artist"), QStringLiteral("Grimes")}, {QStringLiteral("album"), QStringLiteral("Visions")}, {QStringLiteral("duration_ms"), 255000}},
    };
    m_searchTracks = sampleTracks;
    m_recentlyPlayed = sampleTracks;
    m_currentTracks = sampleTracks;
    m_currentListTitle = QStringLiteral("Late Night Coding");
    m_queueTracks = sampleTracks.mid(1);
    m_devices = QVariantList{
        QVariantMap{{QStringLiteral("id"), QStringLiteral("d1")}, {QStringLiteral("name"), QStringLiteral("Glass Music (Lossless)")}, {QStringLiteral("type"), QStringLiteral("Computer")}, {QStringLiteral("active"), true}, {QStringLiteral("volume"), 74}},
        QVariantMap{{QStringLiteral("id"), QStringLiteral("d2")}, {QStringLiteral("name"), QStringLiteral("Smartphone")}, {QStringLiteral("type"), QStringLiteral("Smartphone")}, {QStringLiteral("active"), false}, {QStringLiteral("volume"), 60}},
    };
    m_lyricsFound = true;
    m_lyricsSynced = true;
    m_lyricsLines = QVariantList{
        QVariantMap{{QStringLiteral("time_ms"), 85000}, {QStringLiteral("text"), QStringLiteral("Waiting in a car")}, {QStringLiteral("romaji"), QString()}},
        QVariantMap{{QStringLiteral("time_ms"), 96000}, {QStringLiteral("text"), QStringLiteral("Waiting for a ride in the dark")}, {QStringLiteral("romaji"), QString()}},
        QVariantMap{{QStringLiteral("time_ms"), 108000}, {QStringLiteral("text"), QStringLiteral("The night city grows")}, {QStringLiteral("romaji"), QString()}},
        QVariantMap{{QStringLiteral("time_ms"), 120000}, {QStringLiteral("text"), QStringLiteral("Look at the horizon glow")}, {QStringLiteral("romaji"), QString()}},
        QVariantMap{{QStringLiteral("time_ms"), 134000}, {QStringLiteral("text"), QStringLiteral("The city is my church")}, {QStringLiteral("romaji"), QString()}},
        QVariantMap{{QStringLiteral("time_ms"), 146000}, {QStringLiteral("text"), QStringLiteral("It wraps me in the sparkling twilight")}, {QStringLiteral("romaji"), QString()}},
    };
}

QJsonObject MusicBackend::request(const QJsonObject &obj, int timeoutMs) const {
#ifdef Q_OS_WIN
    QTcpSocket sock;
    sock.connectToHost(QStringLiteral("127.0.0.1"), 43822);
#else
    QLocalSocket sock;
    sock.connectToServer(socketPath());
#endif
    if (!sock.waitForConnected(400)) {
        return {};
    }
    sock.write(QJsonDocument(obj).toJson(QJsonDocument::Compact));
    sock.write("\n");
    sock.flush();
    if (!sock.waitForReadyRead(timeoutMs)) {
        return {};
    }
    QByteArray buf = sock.readAll();
    while (!buf.contains('\n') && sock.waitForReadyRead(500)) {
        buf.append(sock.readAll());
    }
    const int nl = buf.indexOf('\n');
    const QByteArray line = (nl >= 0 ? buf.left(nl) : buf).trimmed();
    return QJsonDocument::fromJson(line).object();
}

void MusicBackend::setView(const QString &view) {
    if (m_activeView != view) {
        m_activeView = view;
        emit viewChanged();
    }
    if (m_mockMode) return;
    if (view == QStringLiteral("home")) { loadPlaylists(); loadRecentlyPlayed(); }
    else if (view == QStringLiteral("liked")) loadLiked();
    else if (view == QStringLiteral("queue")) loadQueue();
    else if (view == QStringLiteral("devices")) loadDevices();
    else if (view == QStringLiteral("playlists")) loadPlaylists();
    else if (view == QStringLiteral("lyrics")) fetchLyrics();
}

void MusicBackend::toggleMini() {
    m_miniMode = !m_miniMode;
    emit miniModeChanged();
}

void MusicBackend::toggleLyrics() {
    m_lyricsOpen = !m_lyricsOpen;
    if (m_lyricsOpen && m_queueOpen) {
        m_queueOpen = false;
        emit queueOpenChanged();
    }
    if (m_activeView != QStringLiteral("now")) {
        m_activeView = QStringLiteral("now");
        emit viewChanged();
    }
    emit lyricsOpenChanged();
    if (m_lyricsOpen) {
        fetchLyrics();
        if (m_spotifyConnected) loadQueue();
    }
}

void MusicBackend::toggleQueue() {
    m_queueOpen = !m_queueOpen;
    if (m_queueOpen && m_lyricsOpen) {
        m_lyricsOpen = false;
        emit lyricsOpenChanged();
    }
    if (m_activeView != QStringLiteral("now")) {
        m_activeView = QStringLiteral("now");
        emit viewChanged();
    }
    emit queueOpenChanged();
    if (m_queueOpen) {
        loadQueue();
    }
}

void MusicBackend::toggleRomaji() {
    m_showRomaji = !m_showRomaji;
    emit romajiChanged();
}

QString MusicBackend::sleepRemainingText() const {
    if (m_sleepRemainingSecs <= 0) return QString();
    const int mins = m_sleepRemainingSecs / 60;
    const int secs = m_sleepRemainingSecs % 60;
    return QStringLiteral("%1:%2").arg(mins).arg(secs, 2, 10, QLatin1Char('0'));
}

void MusicBackend::setSleepTimer(int minutes) {
    m_sleepTimerMins = qMax(0, minutes);
    m_sleepRemainingSecs = m_sleepTimerMins * 60;
    if (m_sleepRemainingSecs > 0) {
        m_sleepTimer.start();
        setStatus(QStringLiteral("Sleep timer set for %1 min").arg(m_sleepTimerMins));
    } else {
        m_sleepTimer.stop();
        setStatus(QStringLiteral("Sleep timer cancelled"));
    }
    emit sleepChanged();
}

void MusicBackend::refreshState() {
    if (m_mockMode) return;
    const QJsonObject res = request({{QStringLiteral("cmd"), QStringLiteral("state")}}, 4500);
    if (!res.value(QStringLiteral("ok")).toBool()) {
        if (m_daemonConnected) {
            m_daemonConnected = false;
            m_source = QStringLiteral("offline");
            emit stateChanged();
        }
        return;
    }
    m_daemonConnected = true;
    const bool wasConn = m_spotifyConnected;
    m_spotifyConnected = res.value(QStringLiteral("connected")).toBool();
    m_clientId = res.value(QStringLiteral("client_id")).toString();
    m_redirectUri = res.value(QStringLiteral("redirect_uri")).toString(m_redirectUri);
    m_authBusy = res.value(QStringLiteral("auth_busy")).toBool();
    m_authMessage = res.value(QStringLiteral("auth_message")).toString();
    m_source = res.value(QStringLiteral("source")).toString();
    m_active = res.value(QStringLiteral("active")).toBool();
    const int newDur = res.value(QStringLiteral("duration_ms")).toInt();
    const int newPos = res.value(QStringLiteral("position_ms")).toInt();
    const QString newTitle = res.value(QStringLiteral("title")).toString();
    const bool newPlaying = res.value(QStringLiteral("playing")).toBool();
    const bool trackChanged = (newTitle != m_title);
    const bool playStateChanged = (newPlaying != m_playing);

    m_durationMs = newDur;
    if (trackChanged || playStateChanged || !newPlaying || !m_posClock.isValid() || qAbs(newPos - m_positionMs) > 200) {
        m_positionMs = newPos;
        m_posAnchorMs = newPos;
        m_posClock.restart();
    }
    m_playing = newPlaying;
    m_title = newTitle;
    m_trackId = res.value(QStringLiteral("track_id")).toString();
    m_trackUri = res.value(QStringLiteral("uri")).toString();
    m_artist = res.value(QStringLiteral("artist")).toString();
    m_artistId = res.value(QStringLiteral("artist_id")).toString();
    m_album = res.value(QStringLiteral("album")).toString();
    m_artUrl = res.value(QStringLiteral("art_url")).toString();
    const int newVol = res.value(QStringLiteral("volume")).toInt();
    if (!m_volHoldClock.isValid() || m_volHoldClock.elapsed() > 1600) {
        m_volume = newVol;
    }
    m_shuffle = res.value(QStringLiteral("shuffle")).toBool();
    m_repeatMode = res.value(QStringLiteral("repeat")).toString(QStringLiteral("off"));
    m_liked = res.value(QStringLiteral("liked")).toBool();
    m_deviceName = res.value(QStringLiteral("device_name")).toString();
    m_deviceType = res.value(QStringLiteral("device_type")).toString();
    m_qualityLabel = res.value(QStringLiteral("quality_label")).toString();
    m_expiryDays = res.value(QStringLiteral("expiry_days")).toInt(-1);
    const QString nm = res.value(QStringLiteral("normalization")).toString();
    if (!nm.isEmpty()) m_normalizationMode = nm;
    emit stateChanged();
    emit progressChanged();

    if (!wasConn && m_spotifyConnected) {
        if (m_statusMessage.contains(QStringLiteral("Opened browser"))) {
            setStatus(QString());
        }
        loadPlaylists();
        loadRecentlyPlayed();
    }
    const QString trackKey = m_artist + QLatin1Char('|') + m_title;
    if (m_active && !m_title.isEmpty() && trackKey != m_lastLyricsTrackKey) {
        m_lastLyricsTrackKey = trackKey;
        m_lyricsLines.clear();
        m_lyricsFound = false;
        m_lyricsSynced = false;
        m_lyricsWordSynced = false;
        emit lyricsChanged();
        fetchLyrics();
        if (m_spotifyConnected) loadQueue();
    }
}

void MusicBackend::playPause() {
    if (m_mockMode) { m_playing = !m_playing; emit stateChanged(); return; }
    request({{QStringLiteral("cmd"), QStringLiteral("toggle")}});
    m_playing = !m_playing;
    m_posAnchorMs = m_positionMs;
    m_posClock.restart();
    emit stateChanged();
    QTimer::singleShot(300, this, &MusicBackend::refreshState);
}

void MusicBackend::nextTrack() {
    if (m_mockMode) return;
    request({{QStringLiteral("cmd"), QStringLiteral("next")}});
    QTimer::singleShot(350, this, &MusicBackend::refreshState);
}

void MusicBackend::prevTrack() {
    if (m_mockMode) return;
    request({{QStringLiteral("cmd"), QStringLiteral("prev")}});
    QTimer::singleShot(350, this, &MusicBackend::refreshState);
}

void MusicBackend::seekTo(int ms) {
    m_positionMs = qBound(0, ms, qMax(0, m_durationMs));
    m_posAnchorMs = m_positionMs;
    m_posClock.restart();
    emit progressChanged();
    if (m_mockMode) return;
    request({{QStringLiteral("cmd"), QStringLiteral("seek")}, {QStringLiteral("position_ms"), m_positionMs}});
}

void MusicBackend::seekDelta(int deltaMs) {
    seekTo(m_positionMs + deltaMs);
}

void MusicBackend::setVolumeLevel(int pct) {
    m_volume = qBound(0, pct, 100);
    m_volHoldClock.restart();
    emit stateChanged();
    if (m_mockMode) return;
    request({{QStringLiteral("cmd"), QStringLiteral("volume")}, {QStringLiteral("value"), m_volume}});
}

void MusicBackend::toggleShuffle() {
    m_shuffle = !m_shuffle;
    emit stateChanged();
    if (m_mockMode) return;
    request({{QStringLiteral("cmd"), QStringLiteral("shuffle")}, {QStringLiteral("value"), m_shuffle}});
}

void MusicBackend::cycleRepeat() {
    if (m_repeatMode == QStringLiteral("off")) m_repeatMode = QStringLiteral("context");
    else if (m_repeatMode == QStringLiteral("context")) m_repeatMode = QStringLiteral("track");
    else m_repeatMode = QStringLiteral("off");
    emit stateChanged();
    if (m_mockMode) return;
    request({{QStringLiteral("cmd"), QStringLiteral("repeat")}, {QStringLiteral("value"), m_repeatMode}});
}

void MusicBackend::toggleLike() {
    if (m_mockMode) { m_liked = !m_liked; emit stateChanged(); return; }
    likeTrack(m_trackId, m_liked);
}

void MusicBackend::likeTrack(const QString &trackId, bool currentlyLiked) {
    if (m_mockMode) { setStatus(currentlyLiked ? QStringLiteral("Removed from Liked Songs") : QStringLiteral("Saved to Liked Songs")); return; }
    if (!m_spotifyConnected || trackId.isEmpty()) {
        setStatus(QStringLiteral("Connect Spotify Web API in Settings to save tracks"));
        return;
    }
    const QJsonObject res = request({
        {QStringLiteral("cmd"), QStringLiteral("toggle_like")},
        {QStringLiteral("track_id"), trackId},
        {QStringLiteral("liked"), currentlyLiked},
    });
    if (res.value(QStringLiteral("ok")).toBool()) {
        const bool newLiked = res.value(QStringLiteral("liked")).toBool();
        if (trackId == m_trackId) {
            m_liked = newLiked;
            emit stateChanged();
        }
        setStatus(newLiked ? QStringLiteral("Saved to Liked Songs") : QStringLiteral("Removed from Liked Songs"));
    } else {
        setStatus(res.value(QStringLiteral("error")).toString());
    }
}

void MusicBackend::search(const QString &query) {
    if (m_mockMode) return;
    const QString trimmed = query.trimmed();
    const int seq = ++m_searchReqSeq;
    if (trimmed.isEmpty()) {
        m_searchTracks.clear();
        m_searchArtists.clear();
        emit listsChanged();
        return;
    }
    std::thread([this, trimmed, seq]() {
        const QJsonObject res = request({
            {QStringLiteral("cmd"), QStringLiteral("search")},
            {QStringLiteral("query"), trimmed},
        }, 8000);
        const bool ok = res.value(QStringLiteral("ok")).toBool();
        const QVariantList tracks = res.value(QStringLiteral("tracks")).toArray().toVariantList();
        const QVariantList artists = res.value(QStringLiteral("artists")).toArray().toVariantList();
        const QString err = res.value(QStringLiteral("error")).toString(QStringLiteral("Search failed"));
        QMetaObject::invokeMethod(this, [this, ok, tracks, artists, err, seq]() {
            if (seq != m_searchReqSeq) return; // ignore stale response
            if (ok) {
                m_searchTracks = tracks;
                m_searchArtists = artists;
                emit listsChanged();
            } else {
                setStatus(err);
            }
        }, Qt::QueuedConnection);
    }).detach();
}

void MusicBackend::openArtist(const QString &artistId, const QString &artistName) {
    const QString cleanId = artistId.trimmed();
    const QString cleanName = artistName.split(QLatin1Char(',')).first().trimmed();
    if (cleanId.isEmpty() && cleanName.isEmpty()) return;

    if (m_activeView != QStringLiteral("artist")) {
        m_activeView = QStringLiteral("artist");
        emit viewChanged();
    }
    m_artistPageName = cleanName;
    m_artistPageArt.clear();
    m_artistPageUri = cleanId.isEmpty() ? QString() : (QStringLiteral("spotify:artist:") + cleanId);
    m_artistPageMeta.clear();
    m_artistPageTracks.clear();
    m_artistPageAlbums.clear();
    if (m_mockMode) {
        m_artistLoading = false;
        m_artistPageMeta = QStringLiteral("Preview Artist");
        m_artistPageTracks = m_searchTracks;
        emit artistChanged();
        return;
    }
    if (!m_spotifyConnected) {
        m_artistLoading = false;
        setStatus(QStringLiteral("Connect Spotify Web API in Settings to view artists"));
        emit artistChanged();
        return;
    }

    const int seq = ++m_artistReqSeq;
    m_artistLoading = true;
    emit artistChanged();

    std::thread([this, cleanId, cleanName, seq]() {
        const QJsonObject res = request({
            {QStringLiteral("cmd"), QStringLiteral("artist_page")},
            {QStringLiteral("id"), cleanId},
            {QStringLiteral("name"), cleanName},
        }, 10000);
        const bool ok = res.value(QStringLiteral("ok")).toBool();
        const QJsonObject aObj = res.value(QStringLiteral("artist")).toObject();
        const QVariantList tracks = res.value(QStringLiteral("tracks")).toArray().toVariantList();
        const QVariantList albums = res.value(QStringLiteral("albums")).toArray().toVariantList();
        const QString err = res.value(QStringLiteral("error")).toString(QStringLiteral("Could not load artist"));
        QMetaObject::invokeMethod(this, [this, ok, aObj, tracks, albums, err, seq]() {
            if (seq != m_artistReqSeq) return;
            m_artistLoading = false;
            if (!ok) {
                setStatus(err);
                emit artistChanged();
                return;
            }
            const QString nm = aObj.value(QStringLiteral("name")).toString();
            if (!nm.isEmpty()) m_artistPageName = nm;
            m_artistPageArt = aObj.value(QStringLiteral("art_url")).toString();
            m_artistPageUri = aObj.value(QStringLiteral("uri")).toString();
            const qint64 followers = aObj.value(QStringLiteral("followers")).toVariant().toLongLong();
            const QString genres = aObj.value(QStringLiteral("genres")).toString();
            QStringList parts;
            if (followers > 0) {
                if (followers >= 1000000) parts << QStringLiteral("%1M followers").arg(followers / 1000000.0, 0, 'f', 1);
                else if (followers >= 1000) parts << QStringLiteral("%1K followers").arg(followers / 1000.0, 0, 'f', 1);
                else parts << QStringLiteral("%1 followers").arg(followers);
            }
            if (!genres.isEmpty()) parts << genres;
            m_artistPageMeta = parts.join(QStringLiteral("  ·  "));
            m_artistPageTracks = tracks;
            m_artistPageAlbums = albums;
            emit artistChanged();
        }, Qt::QueuedConnection);
    }).detach();
}

void MusicBackend::openExternalSpotify(const QString &uriOrId) {
    QString kind = QStringLiteral("track");
    QString id = uriOrId.trimmed();
    if (id.startsWith(QStringLiteral("spotify:"))) {
        const QStringList segs = id.split(QLatin1Char(':'));
        if (segs.size() >= 3) { kind = segs[1]; id = segs[2]; }
    }
    if (id.isEmpty()) return;
    QDesktopServices::openUrl(QUrl(QStringLiteral("https://open.spotify.com/") + kind + QLatin1Char('/') + id));
}

void MusicBackend::loadPlaylists() {
    if (m_mockMode || !m_spotifyConnected) return;
    const QJsonObject res = request({{QStringLiteral("cmd"), QStringLiteral("playlists")}}, 8000);
    if (res.value(QStringLiteral("ok")).toBool()) {
        m_playlists = res.value(QStringLiteral("playlists")).toArray().toVariantList();
        emit listsChanged();
    }
}

void MusicBackend::loadRecentlyPlayed() {
    if (m_mockMode || !m_spotifyConnected) return;
    const QJsonObject res = request({{QStringLiteral("cmd"), QStringLiteral("recently_played")}}, 8000);
    if (res.value(QStringLiteral("ok")).toBool()) {
        m_recentlyPlayed = res.value(QStringLiteral("tracks")).toArray().toVariantList();
        emit listsChanged();
    }
}

void MusicBackend::createPlaylist(const QString &name) {
    const QString clean = name.trimmed();
    if (clean.isEmpty()) return;
    if (m_mockMode) {
        m_playlists.prepend(QVariantMap{
            {QStringLiteral("id"), QStringLiteral("mock_new")},
            {QStringLiteral("name"), clean},
            {QStringLiteral("total"), 0},
            {QStringLiteral("uri"), QStringLiteral("spotify:playlist:mock")}
        });
        emit listsChanged();
        setStatus(QStringLiteral("Created playlist \"%1\"").arg(clean));
        return;
    }
    const QJsonObject res = request({
        {QStringLiteral("cmd"), QStringLiteral("create_playlist")},
        {QStringLiteral("name"), clean},
    }, 8000);
    if (res.value(QStringLiteral("ok")).toBool()) {
        setStatus(QStringLiteral("Created playlist \"%1\"").arg(clean));
        loadPlaylists();
    } else {
        setStatus(res.value(QStringLiteral("error")).toString(QStringLiteral("Could not create playlist")));
    }
}

void MusicBackend::openPlaylist(const QString &id, const QString &name, const QString &uri) {
    m_currentListTitle = name;
    m_currentContextUri = uri;
    m_activeView = QStringLiteral("playlist");
    emit viewChanged();
    emit listsChanged();
    if (m_mockMode) return;
    const QJsonObject res = request({
        {QStringLiteral("cmd"), QStringLiteral("playlist_tracks")},
        {QStringLiteral("id"), id},
    }, 8000);
    if (res.value(QStringLiteral("ok")).toBool()) {
        m_currentTracks = res.value(QStringLiteral("tracks")).toArray().toVariantList();
        emit listsChanged();
    }
}

void MusicBackend::loadLiked() {
    if (m_mockMode || !m_spotifyConnected) return;
    const QJsonObject res = request({{QStringLiteral("cmd"), QStringLiteral("liked_tracks")}}, 8000);
    if (res.value(QStringLiteral("ok")).toBool()) {
        m_currentListTitle = QStringLiteral("Liked Songs");
        m_currentContextUri.clear();
        m_currentTracks = res.value(QStringLiteral("tracks")).toArray().toVariantList();
        emit listsChanged();
    }
}

void MusicBackend::loadQueue() {
    if (m_mockMode || !m_spotifyConnected) return;
    const QJsonObject res = request({{QStringLiteral("cmd"), QStringLiteral("queue")}}, 8000);
    if (res.value(QStringLiteral("ok")).toBool()) {
        m_queueTracks = res.value(QStringLiteral("tracks")).toArray().toVariantList();
        emit listsChanged();
    }
}

void MusicBackend::addToQueue(const QString &uri) {
    if (uri.isEmpty()) return;
    if (m_mockMode) { setStatus(QStringLiteral("Added to queue")); return; }
    const QJsonObject res = request({
        {QStringLiteral("cmd"), QStringLiteral("add_to_queue")},
        {QStringLiteral("uri"), uri},
    }, 8000);
    if (res.value(QStringLiteral("ok")).toBool()) {
        setStatus(QStringLiteral("Added to queue"));
        if (m_queueOpen || m_activeView == QStringLiteral("queue")) loadQueue();
    } else {
        setStatus(res.value(QStringLiteral("error")).toString(QStringLiteral("Could not add to queue")));
    }
}

void MusicBackend::loadDevices() {
    if (m_mockMode || !m_spotifyConnected) return;
    const QJsonObject res = request({{QStringLiteral("cmd"), QStringLiteral("devices")}}, 8000);
    if (res.value(QStringLiteral("ok")).toBool()) {
        m_devices = res.value(QStringLiteral("devices")).toArray().toVariantList();
        emit listsChanged();
    }
}

void MusicBackend::transferDevice(const QString &deviceId) {
    if (m_mockMode) return;
    const QJsonObject res = request({
        {QStringLiteral("cmd"), QStringLiteral("transfer")},
        {QStringLiteral("device_id"), deviceId},
    }, 8000);
    if (res.value(QStringLiteral("ok")).toBool()) {
        setStatus(QStringLiteral("Playback transferred"));
        QTimer::singleShot(450, this, [this]() { loadDevices(); refreshState(); });
    } else {
        setStatus(res.value(QStringLiteral("error")).toString());
    }
}

void MusicBackend::playUri(const QString &uri, const QString &contextUri) {
    if (m_mockMode) return;
    const QJsonObject res = request({
        {QStringLiteral("cmd"), QStringLiteral("play_uri")},
        {QStringLiteral("uri"), uri},
        {QStringLiteral("context_uri"), contextUri},
    }, 8000);
    if (res.value(QStringLiteral("ok")).toBool()) {
        QTimer::singleShot(400, this, &MusicBackend::refreshState);
    } else {
        setStatus(res.value(QStringLiteral("error")).toString(QStringLiteral("Start Spotify on a device first")));
    }
}

void MusicBackend::copySpotifyLink(const QString &uriOrId) {
    QString id = uriOrId;
    if (id.contains(QLatin1Char(':'))) {
        id = id.section(QLatin1Char(':'), -1);
    }
    if (id.isEmpty()) return;
    const QString url = QStringLiteral("https://open.spotify.com/track/") + id;
    if (auto *cb = QGuiApplication::clipboard()) {
        cb->setText(url);
        setStatus(QStringLiteral("Copied Spotify link"));
    }
}

void MusicBackend::setNormalization(const QString &mode) {
    m_normalizationMode = mode;
    emit stateChanged();
    if (m_mockMode) { setStatus(QStringLiteral("Normalization set to %1").arg(mode)); return; }
    const QJsonObject res = request({
        {QStringLiteral("cmd"), QStringLiteral("set_normalization")},
        {QStringLiteral("mode"), mode},
    }, 10000);
    if (res.value(QStringLiteral("ok")).toBool()) {
        setStatus(res.value(QStringLiteral("message")).toString(QStringLiteral("Normalization updated")));
    } else {
        setStatus(res.value(QStringLiteral("error")).toString());
    }
}

void MusicBackend::saveClientId(const QString &cid) {
    m_clientId = cid.trimmed();
    emit stateChanged();
    if (m_mockMode) return;
    request({{QStringLiteral("cmd"), QStringLiteral("set_client_id")}, {QStringLiteral("client_id"), m_clientId}});
    setStatus(QStringLiteral("Saved Client ID"));
}

void MusicBackend::startAuth() {
    if (m_mockMode) return;
    const QJsonObject res = request({{QStringLiteral("cmd"), QStringLiteral("auth_start")}}, 3000);
    if (res.value(QStringLiteral("ok")).toBool()) {
        setStatus(QStringLiteral("Opened browser for Spotify login…"));
        QTimer::singleShot(1500, this, &MusicBackend::refreshState);
    } else {
        setStatus(res.value(QStringLiteral("error")).toString());
    }
}

void MusicBackend::logout() {
    if (m_mockMode) { m_spotifyConnected = false; emit stateChanged(); return; }
    request({{QStringLiteral("cmd"), QStringLiteral("auth_logout")}});
    m_playlists.clear();
    m_recentlyPlayed.clear();
    m_currentTracks.clear();
    m_queueTracks.clear();
    m_devices.clear();
    emit listsChanged();
    refreshState();
    setStatus(QStringLiteral("Disconnected from Spotify Web API"));
}

void MusicBackend::copyRedirectUri() {
    if (auto *cb = QGuiApplication::clipboard()) {
        cb->setText(m_redirectUri);
        setStatus(QStringLiteral("Copied Redirect URI"));
    }
}

void MusicBackend::openSpotifyClient() {
    if (m_mockMode) return;
    const QJsonObject res = request({{QStringLiteral("cmd"), QStringLiteral("open_spotify")}});
    if (res.value(QStringLiteral("ok")).toBool()) {
        setStatus(res.value(QStringLiteral("message")).toString());
    } else {
        setStatus(res.value(QStringLiteral("error")).toString());
    }
}

int MusicBackend::activeLyricIndex() const {
    if (!m_lyricsSynced || m_lyricsLines.isEmpty()) return -1;
    // Tighter +40ms lead for exact Apple Music syllable timestamps; +120ms for line-level LRC.
    const int pos = lyricTimeMs();
    int active = -1;
    for (int i = 0; i < m_lyricsLines.size(); ++i) {
        const int ts = m_lyricsLines[i].toMap().value(QStringLiteral("time_ms")).toInt();
        if (pos >= ts) active = i;
        else break;
    }
    return active;
}

double MusicBackend::activeLyricProgress() const {
    const int idx = activeLyricIndex();
    if (idx < 0 || idx >= m_lyricsLines.size()) return 0.0;
    const QVariantMap line = m_lyricsLines[idx].toMap();
    const int startMs = line.value(QStringLiteral("time_ms")).toInt();
    const int lineDur = line.value(QStringLiteral("duration_ms")).toInt();
    const int pos = lyricTimeMs();
    if (m_lyricsWordSynced && lineDur > 0) {
        return qBound(0.0, static_cast<double>(pos - startMs) / qMax(1, lineDur), 1.0);
    }
    int endMs = (idx + 1 < m_lyricsLines.size())
        ? m_lyricsLines[idx + 1].toMap().value(QStringLiteral("time_ms")).toInt()
        : qMin(m_durationMs > startMs ? m_durationMs : (startMs + 4200), startMs + 5000);
    // LRCLIB timestamps are line-level and include pauses before the next line;
    // sweep across ~78% of the gap (max 4.2s) so pronunciation finishes with the vocal.
    const int gap = qMax(700, endMs - startMs);
    const int span = qBound(650, static_cast<int>(gap * 0.78), 4200);
    return qBound(0.0, static_cast<double>(pos - startMs) / span, 1.0);
}

bool MusicBackend::isInstrumental() const {
    if (!m_lyricsSynced || m_lyricsLines.isEmpty() || !m_active) return false;
    const int firstMs = m_lyricsLines.first().toMap().value(QStringLiteral("time_ms")).toInt();
    if (firstMs >= 2500 && m_positionMs + 250 < firstMs) return true;
    const int idx = activeLyricIndex();
    if (idx < 0) return false;
    const int curMs = m_lyricsLines[idx].toMap().value(QStringLiteral("time_ms")).toInt();
    if (idx + 1 < m_lyricsLines.size()) {
        const int nextMs = m_lyricsLines[idx + 1].toMap().value(QStringLiteral("time_ms")).toInt();
        if ((nextMs - curMs) >= 7500 && m_positionMs > curMs + 4500 && m_positionMs + 250 < nextMs) {
            return true;
        }
    } else if (m_durationMs > curMs + 8000 && m_positionMs > curMs + 5000) {
        return true;
    }
    return false;
}

double MusicBackend::instrumentalProgress() const {
    if (!isInstrumental()) return 0.0;
    const int firstMs = m_lyricsLines.first().toMap().value(QStringLiteral("time_ms")).toInt();
    if (firstMs >= 2500 && m_positionMs + 250 < firstMs) {
        return qBound(0.0, static_cast<double>(m_positionMs) / qMax(1, firstMs), 1.0);
    }
    const int idx = activeLyricIndex();
    if (idx < 0) return 0.0;
    const int curMs = m_lyricsLines[idx].toMap().value(QStringLiteral("time_ms")).toInt();
    if (idx + 1 < m_lyricsLines.size()) {
        const int nextMs = m_lyricsLines[idx + 1].toMap().value(QStringLiteral("time_ms")).toInt();
        const int start = curMs + 4500;
        return qBound(0.0, static_cast<double>(m_positionMs - start) / qMax(1, nextMs - start), 1.0);
    }
    const int start = curMs + 5000;
    return qBound(0.0, static_cast<double>(m_positionMs - start) / qMax(1, m_durationMs - start), 1.0);
}

void MusicBackend::fetchLyrics() {
    if (m_mockMode || m_title.isEmpty()) return;
    if (!m_lyricsLines.isEmpty() && !m_lyricsLoading) return;
    const QString artist = m_artist;
    const QString title = m_title;
    const QString album = m_album;
    const int dur = m_durationMs;
    const QString key = artist + QLatin1Char('|') + title;
    const int seq = ++m_lyricsReqSeq;
    m_lyricsLoading = true;
    emit lyricsChanged();

    std::thread([this, artist, title, album, dur, key, seq]() {
        const QJsonObject res = request({
            {QStringLiteral("cmd"), QStringLiteral("lyrics")},
            {QStringLiteral("artist"), artist},
            {QStringLiteral("title"), title},
            {QStringLiteral("album"), album},
            {QStringLiteral("duration_ms"), dur},
        }, 8000);
        const bool found = res.value(QStringLiteral("found")).toBool();
        const bool synced = res.value(QStringLiteral("synced")).toBool();
        const bool wordSynced = res.value(QStringLiteral("word_synced")).toBool();
        const QVariantList lines = res.value(QStringLiteral("lines")).toArray().toVariantList();
        QMetaObject::invokeMethod(this, [this, found, synced, wordSynced, lines, key, seq]() {
            if (seq != m_lyricsReqSeq) return;
            m_lyricsLoading = false;
            if (key == (m_artist + QLatin1Char('|') + m_title)) {
                m_lyricsFound = found;
                m_lyricsSynced = synced;
                m_lyricsWordSynced = wordSynced;
                m_lyricsLines = lines;
                emit lyricsChanged();
                emit progressChanged();
            }
        }, Qt::QueuedConnection);
    }).detach();
}

QString MusicBackend::formatMs(int ms) const {
    const int total = qMax(0, ms / 1000);
    return QStringLiteral("%1:%2").arg(total / 60).arg(total % 60, 2, 10, QLatin1Char('0'));
}

void MusicBackend::setStatus(const QString &msg) {
    m_statusMessage = msg;
    emit statusChanged();
    if (!msg.isEmpty()) {
        m_statusClearTimer.start();
    } else {
        m_statusClearTimer.stop();
    }
}
