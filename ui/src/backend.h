#pragma once

#include <QElapsedTimer>
#include <QJsonObject>
#include <QObject>
#include <QString>
#include <QTimer>
#include <QVariantList>

class MusicBackend : public QObject {
    Q_OBJECT
    Q_PROPERTY(QString activeView READ activeView NOTIFY viewChanged)
    Q_PROPERTY(bool miniMode READ miniMode NOTIFY miniModeChanged)
    Q_PROPERTY(bool lyricsOpen READ lyricsOpen NOTIFY lyricsOpenChanged)
    Q_PROPERTY(bool queueOpen READ queueOpen NOTIFY queueOpenChanged)
    Q_PROPERTY(bool showRomaji READ showRomaji NOTIFY romajiChanged)
    Q_PROPERTY(bool daemonConnected READ daemonConnected NOTIFY stateChanged)
    Q_PROPERTY(bool spotifyConnected READ spotifyConnected NOTIFY stateChanged)
    Q_PROPERTY(QString clientId READ clientId NOTIFY stateChanged)
    Q_PROPERTY(QString redirectUri READ redirectUri NOTIFY stateChanged)
    Q_PROPERTY(bool authBusy READ authBusy NOTIFY stateChanged)
    Q_PROPERTY(QString authMessage READ authMessage NOTIFY stateChanged)
    Q_PROPERTY(QString source READ source NOTIFY stateChanged)
    Q_PROPERTY(bool hasTrack READ hasTrack NOTIFY stateChanged)
    Q_PROPERTY(bool playing READ playing NOTIFY stateChanged)
    Q_PROPERTY(QString trackId READ trackId NOTIFY stateChanged)
    Q_PROPERTY(QString trackUri READ trackUri NOTIFY stateChanged)
    Q_PROPERTY(QString title READ title NOTIFY stateChanged)
    Q_PROPERTY(QString artist READ artist NOTIFY stateChanged)
    Q_PROPERTY(QString artistId READ artistId NOTIFY stateChanged)
    Q_PROPERTY(QString album READ album NOTIFY stateChanged)
    Q_PROPERTY(QString artUrl READ artUrl NOTIFY stateChanged)
    Q_PROPERTY(int durationMs READ durationMs NOTIFY stateChanged)
    Q_PROPERTY(int positionMs READ positionMs NOTIFY progressChanged)
    Q_PROPERTY(int volume READ volume NOTIFY stateChanged)
    Q_PROPERTY(bool shuffle READ shuffle NOTIFY stateChanged)
    Q_PROPERTY(QString repeatMode READ repeatMode NOTIFY stateChanged)
    Q_PROPERTY(bool liked READ liked NOTIFY stateChanged)
    Q_PROPERTY(QString deviceName READ deviceName NOTIFY stateChanged)
    Q_PROPERTY(QString deviceType READ deviceType NOTIFY stateChanged)
    Q_PROPERTY(QString qualityLabel READ qualityLabel NOTIFY stateChanged)
    Q_PROPERTY(int expiryDays READ expiryDays NOTIFY stateChanged)
    Q_PROPERTY(QString normalizationMode READ normalizationMode NOTIFY stateChanged)
    Q_PROPERTY(int sleepTimerMins READ sleepTimerMins NOTIFY sleepChanged)
    Q_PROPERTY(QString sleepRemainingText READ sleepRemainingText NOTIFY sleepChanged)
    Q_PROPERTY(QString statusMessage READ statusMessage NOTIFY statusChanged)
    Q_PROPERTY(bool artistLoading READ artistLoading NOTIFY artistChanged)
    Q_PROPERTY(QString artistPageName READ artistPageName NOTIFY artistChanged)
    Q_PROPERTY(QString artistPageArt READ artistPageArt NOTIFY artistChanged)
    Q_PROPERTY(QString artistPageUri READ artistPageUri NOTIFY artistChanged)
    Q_PROPERTY(QString artistPageMeta READ artistPageMeta NOTIFY artistChanged)
    Q_PROPERTY(QVariantList artistPageTracks READ artistPageTracks NOTIFY artistChanged)
    Q_PROPERTY(QVariantList artistPageAlbums READ artistPageAlbums NOTIFY artistChanged)

    Q_PROPERTY(QVariantList searchTracks READ searchTracks NOTIFY listsChanged)
    Q_PROPERTY(QVariantList searchArtists READ searchArtists NOTIFY listsChanged)
    Q_PROPERTY(QVariantList playlists READ playlists NOTIFY listsChanged)
    Q_PROPERTY(QVariantList recentlyPlayed READ recentlyPlayed NOTIFY listsChanged)
    Q_PROPERTY(QVariantList currentTracks READ currentTracks NOTIFY listsChanged)
    Q_PROPERTY(QString currentListTitle READ currentListTitle NOTIFY listsChanged)
    Q_PROPERTY(QString currentContextUri READ currentContextUri NOTIFY listsChanged)
    Q_PROPERTY(QVariantList queueTracks READ queueTracks NOTIFY listsChanged)
    Q_PROPERTY(QVariantList devices READ devices NOTIFY listsChanged)
    Q_PROPERTY(QVariantList lyricsLines READ lyricsLines NOTIFY lyricsChanged)
    Q_PROPERTY(bool lyricsSynced READ lyricsSynced NOTIFY lyricsChanged)
    Q_PROPERTY(bool lyricsWordSynced READ lyricsWordSynced NOTIFY lyricsChanged)
    Q_PROPERTY(bool lyricsFound READ lyricsFound NOTIFY lyricsChanged)
    Q_PROPERTY(bool lyricsLoading READ lyricsLoading NOTIFY lyricsChanged)
    Q_PROPERTY(int lyricTimeMs READ lyricTimeMs NOTIFY progressChanged)
    Q_PROPERTY(int activeLyricIndex READ activeLyricIndex NOTIFY progressChanged)
    Q_PROPERTY(double activeLyricProgress READ activeLyricProgress NOTIFY progressChanged)
    Q_PROPERTY(bool isInstrumental READ isInstrumental NOTIFY progressChanged)
    Q_PROPERTY(double instrumentalProgress READ instrumentalProgress NOTIFY progressChanged)

public:
    explicit MusicBackend(bool mockMode = false, const QString &initialView = QStringLiteral("now"), bool mini = false, QObject *parent = nullptr);

    QString activeView() const { return m_activeView; }
    bool miniMode() const { return m_miniMode; }
    bool lyricsOpen() const { return m_lyricsOpen; }
    bool queueOpen() const { return m_queueOpen; }
    bool showRomaji() const { return m_showRomaji; }
    bool daemonConnected() const { return m_daemonConnected; }
    bool spotifyConnected() const { return m_spotifyConnected; }
    QString clientId() const { return m_clientId; }
    QString redirectUri() const { return m_redirectUri; }
    bool authBusy() const { return m_authBusy; }
    QString authMessage() const { return m_authMessage; }
    QString source() const { return m_source; }
    bool hasTrack() const { return m_active; }
    bool playing() const { return m_playing; }
    QString trackId() const { return m_trackId; }
    QString trackUri() const { return m_trackUri; }
    QString title() const { return m_title; }
    QString artist() const { return m_artist; }
    QString artistId() const { return m_artistId; }
    QString album() const { return m_album; }
    QString artUrl() const { return m_artUrl; }
    int durationMs() const { return m_durationMs; }
    int positionMs() const { return m_positionMs; }
    int volume() const { return m_volume; }
    bool shuffle() const { return m_shuffle; }
    QString repeatMode() const { return m_repeatMode; }
    bool liked() const { return m_liked; }
    QString deviceName() const { return m_deviceName; }
    QString deviceType() const { return m_deviceType; }
    QString qualityLabel() const { return m_qualityLabel; }
    int expiryDays() const { return m_expiryDays; }
    QString normalizationMode() const { return m_normalizationMode; }
    int sleepTimerMins() const { return m_sleepTimerMins; }
    QString sleepRemainingText() const;
    QString statusMessage() const { return m_statusMessage; }
    bool artistLoading() const { return m_artistLoading; }
    QString artistPageName() const { return m_artistPageName; }
    QString artistPageArt() const { return m_artistPageArt; }
    QString artistPageUri() const { return m_artistPageUri; }
    QString artistPageMeta() const { return m_artistPageMeta; }
    QVariantList artistPageTracks() const { return m_artistPageTracks; }
    QVariantList artistPageAlbums() const { return m_artistPageAlbums; }

    QVariantList searchTracks() const { return m_searchTracks; }
    QVariantList searchArtists() const { return m_searchArtists; }
    QVariantList playlists() const { return m_playlists; }
    QVariantList recentlyPlayed() const { return m_recentlyPlayed; }
    QVariantList currentTracks() const { return m_currentTracks; }
    QString currentListTitle() const { return m_currentListTitle; }
    QString currentContextUri() const { return m_currentContextUri; }
    QVariantList queueTracks() const { return m_queueTracks; }
    QVariantList devices() const { return m_devices; }
    QVariantList lyricsLines() const { return m_lyricsLines; }
    bool lyricsSynced() const { return m_lyricsSynced; }
    bool lyricsWordSynced() const { return m_lyricsWordSynced; }
    bool lyricsFound() const { return m_lyricsFound; }
    bool lyricsLoading() const { return m_lyricsLoading; }
    int lyricTimeMs() const { return m_positionMs + (m_lyricsWordSynced ? 40 : 120); }
    int activeLyricIndex() const;
    double activeLyricProgress() const;
    bool isInstrumental() const;
    double instrumentalProgress() const;

    Q_INVOKABLE void setView(const QString &view);
    Q_INVOKABLE void toggleMini();
    Q_INVOKABLE void toggleLyrics();
    Q_INVOKABLE void toggleQueue();
    Q_INVOKABLE void toggleRomaji();
    Q_INVOKABLE void refreshState();
    Q_INVOKABLE void playPause();
    Q_INVOKABLE void nextTrack();
    Q_INVOKABLE void prevTrack();
    Q_INVOKABLE void seekTo(int ms);
    Q_INVOKABLE void seekDelta(int deltaMs);
    Q_INVOKABLE void setVolumeLevel(int pct);
    Q_INVOKABLE void toggleShuffle();
    Q_INVOKABLE void cycleRepeat();
    Q_INVOKABLE void toggleLike();
    Q_INVOKABLE void likeTrack(const QString &trackId, bool currentlyLiked = false);
    Q_INVOKABLE void search(const QString &query);
    Q_INVOKABLE void loadPlaylists();
    Q_INVOKABLE void loadRecentlyPlayed();
    Q_INVOKABLE void createPlaylist(const QString &name);
    Q_INVOKABLE void openPlaylist(const QString &id, const QString &name, const QString &uri);
    Q_INVOKABLE void loadLiked();
    Q_INVOKABLE void loadQueue();
    Q_INVOKABLE void addToQueue(const QString &uri);
    Q_INVOKABLE void loadDevices();
    Q_INVOKABLE void transferDevice(const QString &deviceId);
    Q_INVOKABLE void playUri(const QString &uri, const QString &contextUri = QString());
    Q_INVOKABLE void openArtist(const QString &artistId, const QString &artistName);
    Q_INVOKABLE void openExternalSpotify(const QString &uriOrId);
    Q_INVOKABLE void copySpotifyLink(const QString &uriOrId);
    Q_INVOKABLE void setNormalization(const QString &mode);
    Q_INVOKABLE void setSleepTimer(int minutes);
    Q_INVOKABLE void saveClientId(const QString &cid);
    Q_INVOKABLE void startAuth();
    Q_INVOKABLE void logout();
    Q_INVOKABLE void copyRedirectUri();
    Q_INVOKABLE void openSpotifyClient();
    Q_INVOKABLE void fetchLyrics();
    Q_INVOKABLE QString formatMs(int ms) const;

signals:
    void viewChanged();
    void miniModeChanged();
    void lyricsOpenChanged();
    void queueOpenChanged();
    void romajiChanged();
    void sleepChanged();
    void stateChanged();
    void progressChanged();
    void listsChanged();
    void artistChanged();
    void lyricsChanged();
    void statusChanged();

private:
    QJsonObject request(const QJsonObject &obj, int timeoutMs = 4500) const;
    void loadMockData();
    void setStatus(const QString &msg);

    bool m_mockMode = false;
    QString m_activeView;
    bool m_miniMode = false;
    bool m_lyricsOpen = false;
    bool m_queueOpen = false;
    bool m_showRomaji = false;
    bool m_daemonConnected = false;
    bool m_spotifyConnected = false;
    QString m_clientId;
    QString m_redirectUri = QStringLiteral("http://127.0.0.1:43821/callback");
    bool m_authBusy = false;
    QString m_authMessage;
    QString m_source = QStringLiteral("offline");
    bool m_active = false;
    bool m_playing = false;
    QString m_trackId;
    QString m_trackUri;
    QString m_title;
    QString m_artist;
    QString m_artistId;
    QString m_album;
    QString m_artUrl;
    int m_durationMs = 0;
    int m_positionMs = 0;
    int m_posAnchorMs = 0;
    QElapsedTimer m_posClock;
    QElapsedTimer m_volHoldClock;
    int m_volume = 80;
    bool m_shuffle = false;
    QString m_repeatMode = QStringLiteral("off");
    bool m_liked = false;
    QString m_deviceName;
    QString m_deviceType;
    QString m_qualityLabel;
    int m_expiryDays = -1;
    QString m_normalizationMode = QStringLiteral("auto");
    int m_sleepTimerMins = 0;
    int m_sleepRemainingSecs = 0;
    QString m_statusMessage;

    QVariantList m_searchTracks;
    QVariantList m_searchArtists;
    QVariantList m_playlists;
    bool m_artistLoading = false;
    int m_artistReqSeq = 0;
    QString m_artistPageName;
    QString m_artistPageArt;
    QString m_artistPageUri;
    QString m_artistPageMeta;
    QVariantList m_artistPageTracks;
    QVariantList m_artistPageAlbums;
    QVariantList m_recentlyPlayed;
    QVariantList m_currentTracks;
    QString m_currentListTitle;
    QString m_currentContextUri;
    QVariantList m_queueTracks;
    QVariantList m_devices;
    QVariantList m_lyricsLines;
    bool m_lyricsSynced = false;
    bool m_lyricsWordSynced = false;
    bool m_lyricsFound = false;
    bool m_lyricsLoading = false;
    int m_lyricsReqSeq = 0;
    int m_searchReqSeq = 0;
    QString m_lastLyricsTrackKey;

    QTimer m_pollTimer;
    QTimer m_tickTimer;
    QTimer m_sleepTimer;
    QTimer m_statusClearTimer;
};
