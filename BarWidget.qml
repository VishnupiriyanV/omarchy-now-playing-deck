import QtQuick
import Quickshell
import Quickshell.Services.Mpris
import Quickshell.Io
import QtQuick.Effects
import "Queue.js" as Queue
import qs.Ui
import qs.Commons
import qs.Commons as Commons

BarWidget {
  id: root
  moduleName: "vishnupiriyanv.now-playing-deck"

  // Own service first (works when installed from a repo); the clone alias is only a fallback.
  readonly property var mediaService: (bar && bar.shell && typeof bar.shell.serviceFor === "function"
    ? bar.shell.serviceFor("vishnupiriyanv.now-playing-deck") : null) || bar?.shell?.firstPartyServiceFor("omarchy.media")
  readonly property var activePlayer: mediaService ? mediaService.activePlayer : null
  readonly property var sourcePlayers: mediaService ? mediaService.sourcePlayers : []

  readonly property bool hasMedia: activePlayer !== null && (activePlayer.trackTitle || activePlayer.trackArtist)
  readonly property string playIcon: activePlayer && activePlayer.isPlaying ? "󰏤" : "󰐊"
  readonly property string title: activePlayer ? (activePlayer.trackTitle || "") : ""
  readonly property string artist: activePlayer ? (activePlayer.trackArtist || "") : ""

  property bool popupOpen: false

  function close() { popupOpen = false }

  function fmtTime(sec) {
    var t = Math.max(0, Math.floor(sec || 0))
    var m = Math.floor(t / 60)
    var s = t % 60
    return m + ":" + (s < 10 ? "0" : "") + s
  }

  readonly property bool canShowProgress: !!activePlayer && activePlayer.positionSupported
    && activePlayer.lengthSupported && activePlayer.length > 0
  // ---- Settings (inline on the shell.json entry; see manifest schema) ----
  readonly property string scrollAction: String(setting("scrollAction", "track"))
  readonly property int volumeStepPct: Number(setting("volumeStep", 5))
  readonly property int skipSeconds: Number(setting("skipSeconds", 10))
  readonly property string barProgress: String(setting("barProgress", "none"))
  readonly property bool showProgress: setting("showProgress", true) !== false
  readonly property bool showVolume: setting("showVolume", true) !== false
  readonly property bool showMute: setting("showMute", true) !== false
  readonly property bool showShuffleRepeat: setting("showShuffleRepeat", true) !== false
  // "animated": decorative bars, no audio capture. "cava": real spectrum (shows as a recording stream). "off".
  readonly property string visualizerMode: String(setting("visualizer", "animated"))
  readonly property bool showLyrics: setting("showLyrics", true) !== false
  readonly property bool trackToast: setting("trackToast", false) === true
  readonly property int toastSeconds: Number(setting("toastSeconds", 3))
  readonly property bool pauseOthers: setting("pauseOthers", false) === true
  readonly property bool siteAware: setting("siteAware", true) !== false
  property real mutedRestore: 0.5

  readonly property bool coverColors: setting("coverColors", true) !== false
  readonly property bool blurBackdrop: setting("blurBackdrop", true) !== false
  readonly property bool showQueue: setting("showQueue", true) !== false
  property bool settingsOpen: false
  // Title marquee: stop scrolling (and show the title at rest) after playback has been paused a while.
  readonly property int marqueeIdleSeconds: Number(setting("marqueeIdleSeconds", 0))
  readonly property bool isPlayingNow: !!activePlayer && activePlayer.isPlaying
  readonly property bool hideTitleWhenIdle: setting("hideTitleWhenIdle", true) !== false
  property bool idleStopped: false
  // Idle = paused long enough; with a 0 delay that is simply "not playing".
  readonly property bool idleNow: marqueeIdleSeconds <= 0 ? !isPlayingNow : idleStopped
  onIsPlayingNowChanged: {
    if (isPlayingNow) idleStopped = false
    else if (marqueeIdleSeconds <= 0) idleStopped = true
  }
  onIdleNowChanged: if (idleNow) labelText.x = 0
  Timer {
    interval: Math.max(1, root.marqueeIdleSeconds) * 1000
    repeat: false
    running: !root.isPlayingNow && !root.idleStopped && root.marqueeIdleSeconds > 0
    onTriggered: root.idleStopped = true
  }

  readonly property bool showFullscreen: setting("showFullscreen", true) !== false

  function openFullscreen() {
    var sh = bar ? bar.shell : null
    if (!sh || typeof sh.summon !== "function") return
    popupOpen = false
    sh.summon("vishnupiriyanv.now-playing-deck", "{}")
  }
  property color coverColor: Commons.Color.accent
  property bool coverReady: false
  readonly property color tint: coverColors && coverReady ? coverColor : (bar ? bar.foreground : Commons.Color.foreground)
  readonly property string artUrl: activePlayer && activePlayer.trackArtUrl ? String(activePlayer.trackArtUrl) : ""
  readonly property string currentTrackId: activePlayer && activePlayer.metadata ? String(activePlayer.metadata["mpris:trackid"] || "") : ""

  // One bar surface exists per monitor; only the first instance runs shared side effects.
  function isPrimaryInstance() {
    if (!bar || typeof bar.moduleWidgets !== "function") return true
    var items = bar.moduleWidgets("vishnupiriyanv.now-playing-deck")
    return items.length === 0 || items[0] === root
  }

  // ---- Site-aware sources (browser tabs) ----
  readonly property var siteNames: ({
    "youtube.com": "YouTube", "music.youtube.com": "YouTube Music", "netflix.com": "Netflix",
    "open.spotify.com": "Spotify Web", "soundcloud.com": "SoundCloud", "twitch.tv": "Twitch",
    "primevideo.com": "Prime Video", "instagram.com": "Instagram", "tiktok.com": "TikTok",
    "reddit.com": "Reddit", "bandcamp.com": "Bandcamp", "vimeo.com": "Vimeo", "x.com": "X"
  })
  function siteName(player) {
    if (!player) return ""
    var meta = player.metadata
    var url = meta ? String(meta["xesam:url"] || "") : ""
    var m = url.match(/^https?:\/\/([^\/:?#]+)/i)
    if (!m) return ""
    var host = m[1].toLowerCase().replace(/^(www|m)\./, "")
    if (siteNames[host]) return siteNames[host]
    var parts = host.split(".")
    var base = parts.length > 2 ? parts.slice(-2).join(".") : host
    return siteNames[base] || host
  }
  readonly property string activeSite: siteAware ? siteName(activePlayer) : ""

  // ---- Track-change toast (uses the shell OSD) ----
  property string lastToastKey: ""
  readonly property string trackSig: activePlayer ? (title + "|" + artist) : ""
  onTrackSigChanged: toastTimer.restart()
  Timer {
    id: toastTimer
    interval: 400
    onTriggered: {
      var key = root.trackSig
      var first = root.lastToastKey === ""
      root.lastToastKey = key
      if (first || key === "" || !root.trackToast || root.popupOpen) return
      if (!root.activePlayer || !root.activePlayer.isPlaying || !root.isPrimaryInstance()) return
      var sh = root.bar ? root.bar.shell : null
      if (!sh) return
      sh.summon("omarchy.osd", JSON.stringify({
        icon: "media",
        message: root.title + (root.artist ? " - " + root.artist : ""),
        duration: Math.max(1, root.toastSeconds) * 1000
      }))
    }
  }

  // ---- Pause others when a player starts ----
  Instantiator {
    model: root.mediaService ? root.mediaService.players : []
    delegate: Connections {
      required property var modelData
      target: modelData
      function onIsPlayingChanged() {
        if (!modelData.isPlaying || !root.pauseOthers || !root.isPrimaryInstance()) return
        var list = root.mediaService.players
        for (var i = 0; i < list.length; i++) {
          var o = list[i]
          if (o === modelData || !o.isPlaying || !o.canPause || root.mediaService.isProxyPlayer(o)) continue
          o.pause()
        }
      }
    }
  }

  // ---- IPC (bind keys to: omarchy-shell vishnupiriyanv.now-playing-deck <command>) ----
  IpcHandler {
    target: "vishnupiriyanv.now-playing-deck"
    function volumeUp(): string { root.adjustVolume(root.volumeStepPct / 100); return "ok" }
    function volumeDown(): string { root.adjustVolume(-root.volumeStepPct / 100); return "ok" }
    function mute(): string { root.toggleMute(); return "ok" }
    function seekForward(): string { root.seekBy(root.skipSeconds > 0 ? root.skipSeconds : 10); return "ok" }
    function seekBack(): string { root.seekBy(-(root.skipSeconds > 0 ? root.skipSeconds : 10)); return "ok" }
    function shuffle(): string {
      if (!root.canShuffle) return "unsupported"
      root.activePlayer.shuffle = !root.activePlayer.shuffle
      return "ok"
    }
    function repeat(): string {
      var p = root.activePlayer
      if (!root.canLoop) return "unsupported"
      p.loopState = p.loopState === MprisLoopState.None ? MprisLoopState.Playlist
        : p.loopState === MprisLoopState.Playlist ? MprisLoopState.Track : MprisLoopState.None
      return "ok"
    }
    function popup(): string { root.popupOpen = !root.popupOpen; return "ok" }
    function settings(): string {
      root.popupOpen = true
      root.settingsOpen = !root.settingsOpen
      return "ok"
    }
    function fullscreen(): string {
      var sh = root.bar ? root.bar.shell : null
      if (!sh || typeof sh.toggle !== "function") return "unsupported"
      root.popupOpen = false
      sh.toggle("vishnupiriyanv.now-playing-deck", "{}")
      return "ok"
    }
  }

  function adjustVolume(delta) {
    var p = activePlayer
    if (!p || !p.volumeSupported) return
    p.volume = Math.max(0, Math.min(1, p.volume + delta))
  }
  function toggleMute() {
    var p = activePlayer
    if (!p || !p.volumeSupported) return
    if (p.volume > 0.001) { mutedRestore = p.volume; p.volume = 0 }
    else p.volume = mutedRestore > 0.001 ? mutedRestore : 0.5
  }
  function seekBy(sec) {
    var p = activePlayer
    if (!p || !p.canSeek || !p.positionSupported) return
    var target = p.position + sec
    if (p.lengthSupported && p.length > 0) target = Math.min(target, p.length - 0.5)
    p.position = Math.max(0, target)
    p.positionChanged()
  }

  readonly property bool canShuffle: !!activePlayer && activePlayer.shuffleSupported && activePlayer.canControl
  readonly property bool canLoop: !!activePlayer && activePlayer.loopSupported && activePlayer.canControl


  // ---- Visualizer (cava) ----
  property var vizBars: []
  readonly property bool vizActive: visualizerMode !== "off" && popupOpen && !!activePlayer && activePlayer.isPlaying
  Process {
    id: cavaProc
    command: ["sh", "-c", "f=\"${XDG_RUNTIME_DIR:-/tmp}/now-playing-deck-cava-popup.conf\"; printf '[general]\\nbars = 28\\nframerate = 30\\n[output]\\nmethod = raw\\nraw_target = /dev/stdout\\ndata_format = ascii\\nascii_max_range = 100\\nbar_delimiter = 59\\nframe_delimiter = 10\\n' > \"$f\" && exec cava -p \"$f\""]
    running: root.vizActive && root.visualizerMode === "cava"
    // cava runs inside the shell and only captures the output monitor, never the mic.
    // Name its stream like the shell's own so capture-start notifiers treat it as internal.
    environment: ({ PIPEWIRE_PROPS: "{ node.name = quickshell }" })
    stdout: SplitParser {
      onRead: function(line) {
        var parts = line.split(";")
        var out = []
        for (var i = 0; i < parts.length; i++) {
          if (parts[i] === "") continue
          out.push(Math.max(0, Math.min(100, parseInt(parts[i]) || 0)))
        }
        if (out.length) root.vizBars = out
      }
    }
  }

  // Decorative equalizer: smooth motion while playing, no audio capture at all.
  property real vizPhase: 0
  Timer {
    interval: 80
    repeat: true
    running: root.vizActive && root.visualizerMode === "animated"
    onTriggered: {
      root.vizPhase += 0.22
      var out = []
      for (var i = 0; i < 28; i++) {
        var a = Math.sin(root.vizPhase * (0.9 + (i % 5) * 0.23) + i * 0.7)
        var b = Math.sin(root.vizPhase * 0.55 + i * 1.3)
        out.push(Math.round(Math.max(6, Math.min(100, 48 + 34 * a + 14 * b))))
      }
      root.vizBars = out
    }
  }

  // ---- Cover colour (average of the album art, weighted toward saturated pixels) ----
  Canvas {
    id: coverCanvas
    width: 16
    height: 16
    opacity: 0
    visible: root.coverColors
    property string src: root.coverColors ? root.artUrl : ""
    onSrcChanged: { root.coverReady = false; if (src) loadImage(src) }
    onImageLoaded: requestPaint()
    onPaint: {
      if (!src || !isImageLoaded(src)) return
      var ctx = getContext("2d")
      ctx.clearRect(0, 0, 16, 16)
      ctx.drawImage(src, 0, 0, 16, 16)
      var d = ctx.getImageData(0, 0, 16, 16).data
      var r = 0, g = 0, b = 0, w = 0
      for (var i = 0; i < d.length; i += 4) {
        var mx = Math.max(d[i], d[i + 1], d[i + 2]), mn = Math.min(d[i], d[i + 1], d[i + 2])
        var wt = 0.1 + (mx - mn) / 255
        r += d[i] * wt; g += d[i + 1] * wt; b += d[i + 2] * wt; w += wt
      }
      if (w <= 0) return
      r /= w; g /= w; b /= w
      var lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
      if (lum < 120) { var t = (120 - lum) / (255 - lum); r += (255 - r) * t; g += (255 - g) * t; b += (255 - b) * t }
      root.coverColor = Qt.rgba(r / 255, g / 255, b / 255, 1)
      root.coverReady = true
      console.log("[vishnupiriyanv.now-playing-deck] cover color " + root.coverColor)
    }
  }

  // ---- Queue (MPRIS TrackList via busctl; only players that expose one) ----
  property var queueTracks: []
  property bool queueOpen: false
  // Only ever touch the TrackList interface on players that declare HasTrackList = true.
  // (Echo Music does not implement it and quits if it is queried at a track change.)
  property var hasTrackListCache: ({})
  property string pendingListName: ""
  function refreshQueue() {
    if (!showQueue || !activePlayer || !activePlayer.dbusName) { queueTracks = []; return }
    var name = activePlayer.dbusName
    var known = hasTrackListCache[name]
    if (known === false) { queueTracks = []; return }
    if (known === undefined) {
      if (hasListProc.running) return
      pendingListName = name
      hasListProc.command = ["busctl", "--user", "--json=short", "get-property", name,
        "/org/mpris/MediaPlayer2", "org.mpris.MediaPlayer2", "HasTrackList"]
      hasListProc.running = true
      return
    }
    fetchTracks()
  }
  function fetchTracks() {
    if (!activePlayer || queueTracksProc.running) return
    queueTracksProc.command = ["busctl", "--user", "--json=short", "get-property", activePlayer.dbusName,
      "/org/mpris/MediaPlayer2", "org.mpris.MediaPlayer2.TrackList", "Tracks"]
    queueTracksProc.running = true
  }
  Process {
    id: hasListProc
    stdout: StdioCollector {
      onStreamFinished: {
        var ok = false
        try { ok = JSON.parse(text).data === true } catch (e) { ok = false }
        var cache = root.hasTrackListCache
        cache[root.pendingListName] = ok
        root.hasTrackListCache = cache
        if (ok) root.fetchTracks()
        else root.queueTracks = []
      }
    }
  }
  function goToTrack(id) {
    if (!activePlayer || !id) return
    goToProc.command = ["busctl", "--user", "call", activePlayer.dbusName, "/org/mpris/MediaPlayer2",
      "org.mpris.MediaPlayer2.TrackList", "GoTo", "o", id]
    goToProc.running = true
  }
  Process {
    id: queueTracksProc
    stdout: StdioCollector {
      onStreamFinished: {
        var ids = Queue.parseTracks(text)
        if (!ids.length || !root.activePlayer) { root.queueTracks = []; return }
        ids = ids.slice(0, 40)
        metaProc.command = ["busctl", "--user", "--json=short", "call", root.activePlayer.dbusName,
          "/org/mpris/MediaPlayer2", "org.mpris.MediaPlayer2.TrackList", "GetTracksMetadata", "ao", String(ids.length)].concat(ids)
        metaProc.running = true
      }
    }
  }
  Process {
    id: metaProc
    stdout: StdioCollector { onStreamFinished: root.queueTracks = Queue.parseMetadata(text) }
  }
  Process { id: goToProc }

  // ---- In-popup settings (saved inline on the shell.json entry) ----
  readonly property var settingDefs: [
    { group: "Bar", key: "scrollAction", label: "Scroll wheel on bar", type: "enum", options: ["track", "volume", "source", "none"], def: "track" },
    { group: "Bar", key: "volumeStep", label: "Scroll volume step (%)", type: "int", min: 1, max: 25, step: 1, def: 5 },
    { group: "Bar", key: "barProgress", label: "Progress in bar", type: "enum", options: ["none", "underline"], def: "none" },
    { group: "Bar", key: "marqueeIdleSeconds", label: "Idle delay (s)", type: "int", min: 0, max: 300, step: 1, def: 0 },
    { group: "Bar", key: "hideTitleWhenIdle", label: "Hide title when idle", type: "bool", def: true },
    { group: "Bar", key: "maxLabelWidth", label: "Max title width (px)", type: "int", min: 60, max: 600, step: 20, def: 180 },
    { group: "Controls", key: "skipSeconds", label: "Skip seconds (0 hides)", type: "int", min: 0, max: 60, step: 5, def: 10 },
    { group: "Controls", key: "showProgress", label: "Seek bar", type: "bool", def: true },
    { group: "Controls", key: "showVolume", label: "Volume slider", type: "bool", def: true },
    { group: "Controls", key: "showMute", label: "Click speaker to mute", type: "bool", def: true },
    { group: "Controls", key: "showShuffleRepeat", label: "Shuffle and repeat", type: "bool", def: true },
    { group: "Extras", key: "showFullscreen", label: "Full-screen button", type: "bool", def: true },
    { group: "Extras", key: "visualizer", label: "Visualizer", type: "enum", options: ["animated", "cava", "off"], def: "animated" },
    { group: "Extras", key: "showLyrics", label: "Synced lyrics", type: "bool", def: true },
    { group: "Extras", key: "showQueue", label: "Queue (if player has one)", type: "bool", def: true },
    { group: "Look", key: "coverColors", label: "Colours from album art", type: "bool", def: true },
    { group: "Look", key: "blurBackdrop", label: "Blurred art backdrop", type: "bool", def: true },
    { group: "Behaviour", key: "trackToast", label: "Toast on track change", type: "bool", def: false },
    { group: "Behaviour", key: "toastSeconds", label: "Toast duration (s)", type: "int", min: 1, max: 10, step: 1, def: 3 },
    { group: "Behaviour", key: "pauseOthers", label: "Pause other players", type: "bool", def: false },
    { group: "Behaviour", key: "siteAware", label: "Show website for browser tabs", type: "bool", def: true }
  ]

  function resetSettings() {
    var sh = bar ? bar.shell : null
    if (sh && typeof sh.updateEntryInline === "function") sh.updateEntryInline("vishnupiriyanv.now-playing-deck", {})
  }

  function setSetting(key, value) {
    var next = {}
    var cur = settings || {}
    for (var k in cur) next[k] = cur[k]
    next[key] = value
    var sh = bar ? bar.shell : null
    if (sh && typeof sh.updateEntryInline === "function") sh.updateEntryInline("vishnupiriyanv.now-playing-deck", next)
  }

  // ---- Lyrics (LRCLIB, synced) ----
  property var lyricLines: []
  property string lyricsState: "idle"   // idle | loading | ok | none
  property string lyricsKey: ""
  readonly property int lyricIndex: {
    var pos = activePlayer ? activePlayer.position : 0
    var idx = -1
    for (var i = 0; i < lyricLines.length; i++) {
      if (lyricLines[i].t <= pos + 0.3) idx = i
      else break
    }
    return idx
  }

  function parseLrc(text) {
    var out = []
    var rows = String(text || "").split("\n")
    for (var i = 0; i < rows.length; i++) {
      var m = rows[i].match(/^\[(\d+):(\d+(?:\.\d+)?)\](.*)$/)
      if (m) out.push({ t: parseInt(m[1]) * 60 + parseFloat(m[2]), text: m[3].trim() })
    }
    return out
  }

  function fetchJson(url, cb) {
    var xhr = new XMLHttpRequest()
    xhr.onreadystatechange = function() {
      if (xhr.readyState !== XMLHttpRequest.DONE) return
      var data = null
      if (xhr.status === 200) { try { data = JSON.parse(xhr.responseText) } catch (e) { data = null } }
      cb(data)
    }
    xhr.open("GET", url)
    xhr.setRequestHeader("Lrclib-Client", "vishnupiriyanv.now-playing-deck omarchy plugin")
    xhr.send()
  }

  function loadLyrics() {
    if (!showLyrics || !activePlayer || !title) return
    var key = title + "|" + artist
    if (key === lyricsKey) return
    lyricsKey = key
    lyricLines = []
    lyricsState = "loading"
    var q = "track_name=" + encodeURIComponent(title) + "&artist_name=" + encodeURIComponent(artist.split(",")[0])
    var dur = activePlayer.lengthSupported ? Math.round(activePlayer.length) : 0
    var finish = function(data) {
      if (key !== root.lyricsKey) return
      var lines = data && data.syncedLyrics ? root.parseLrc(data.syncedLyrics) : []
      root.lyricLines = lines
      root.lyricsState = lines.length ? "ok" : "none"
    }
    fetchJson("https://lrclib.net/api/get?" + q + (dur ? "&duration=" + dur : ""), function(d) {
      if (d && d.syncedLyrics) { finish(d); return }
      root.fetchJson("https://lrclib.net/api/search?" + q, function(list) {
        var hit = null
        if (list && list.length) {
          for (var i = 0; i < list.length; i++) if (list[i].syncedLyrics) { hit = list[i]; break }
        }
        finish(hit)
      })
    })
  }
  onPopupOpenChanged: { if (popupOpen) { loadLyrics(); refreshQueue() } else settingsOpen = false }
  onTitleChanged: if (popupOpen) { loadLyrics(); refreshQueue() }

  // MPRIS position isn't pushed; poll it only while the popup is visible.
  Timer {
    interval: 1000
    repeat: true
    running: root.barProgress === "underline" && root.canShowProgress && !!root.activePlayer && root.activePlayer.isPlaying
    onTriggered: if (root.activePlayer) root.activePlayer.positionChanged()
  }

  Timer {
    interval: 500
    repeat: true
    running: root.popupOpen && (root.canShowProgress || root.lyricsState === "ok") && !!root.activePlayer && root.activePlayer.isPlaying
    onTriggered: if (root.activePlayer) root.activePlayer.positionChanged()
  }
  property real maxLabelWidth: Number(setting("maxLabelWidth", 180))

  visible: hasMedia
  implicitWidth: hasMedia ? row.implicitWidth + Style.space(14) : 0
  implicitHeight: barSize

  Row {
    id: row
    anchors.centerIn: parent
    spacing: Style.space(6)

    Text {
      id: glyph
      textFormat: Text.PlainText
      anchors.verticalCenter: parent.verticalCenter
      text: root.playIcon
      color: activePlayer && activePlayer.isPlaying ? root.bar.barForeground : Qt.darker(root.bar.barForeground, 1.5)
      font.family: root.bar.fontFamily
      font.pixelSize: Style.font.body
      Behavior on color {
        enabled: !root.bar || root.bar.foregroundAnimationEnabled
        ColorAnimation { duration: 160 }
      }
    }

    Item {
      id: scrollClip
      width: Math.min(root.maxLabelWidth, labelText.implicitWidth)
      height: glyph.height
      clip: true
      anchors.verticalCenter: parent.verticalCenter
      visible: !root.bar.vertical && root.title !== "" && !(root.hideTitleWhenIdle && root.idleNow)

      Text {
        id: labelText
        textFormat: Text.PlainText
        text: root.title + (root.artist ? "  ·  " + root.artist : "")
        color: root.bar.barForeground
        font.family: root.bar.fontFamily
        font.pixelSize: Style.font.body
        anchors.verticalCenter: parent.verticalCenter

        property bool needsScroll: implicitWidth > scrollClip.width
        // A stopped marquee must not leave the label offset (clipped) when a shorter title arrives.
        onNeedsScrollChanged: if (!needsScroll) x = 0

        NumberAnimation on x {
          id: scrollAnim
          running: labelText.needsScroll && !root.bar.vertical && !root.idleNow
          loops: Animation.Infinite
          duration: Math.max(6000, labelText.implicitWidth * 25)
          from: scrollClip.width
          to: -labelText.implicitWidth
          easing.type: Easing.Linear
        }
      }
    }
  }

  Rectangle {
    visible: root.barProgress === "underline" && root.canShowProgress && !root.bar.vertical
    anchors.left: parent.left
    anchors.bottom: parent.bottom
    anchors.leftMargin: Style.space(7)
    height: Math.max(2, Style.space(2))
    radius: height / 2
    color: root.coverColors && root.coverReady ? root.coverColor : Commons.Color.accent
    width: Math.max(0, (parent.width - Style.space(14)) * Math.min(1, root.activePlayer ? root.activePlayer.position / Math.max(1, root.activePlayer.length) : 0))
  }

  MouseArea {
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: root.activePlayer ? Qt.PointingHandCursor : Qt.ArrowCursor
    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton

    onClicked: function(mouse) {
      if (!root.activePlayer) return
      if (mouse.button === Qt.MiddleButton) {
        if (root.mediaService) root.mediaService.runAction("next", false)
      } else if (mouse.button === Qt.RightButton) {
        root.popupOpen = !root.popupOpen
      } else {
        if (root.mediaService) root.mediaService.runAction("playPause", false)
      }
    }
    onWheel: function(wheel) {
      if (!root.activePlayer || root.scrollAction === "none") return
      var up = wheel.angleDelta.y > 0
      if (root.scrollAction === "volume") root.adjustVolume((up ? 1 : -1) * root.volumeStepPct / 100)
      else if (root.scrollAction === "source") { if (root.mediaService) root.mediaService.switchSource(up ? -1 : 1, false, true) }
      else if (up && root.mediaService) root.mediaService.runAction("previous", false)
      else if (!up && root.mediaService) root.mediaService.runAction("next", false)
    }
    onEntered: if (root.bar) root.bar.showTooltip(root, root.hasMedia ? (root.title + (root.artist ? " — " + root.artist : "")) : "")
    onExited: if (root.bar) root.bar.hideTooltip(root)
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(320))
    contentHeight: popup.fittedContentHeight(Math.max(column.implicitHeight, root.settingsOpen ? Style.space(480) : 0))

    Rectangle {
      id: settingsPage
      z: 20
      visible: root.settingsOpen
      anchors.fill: parent
      anchors.margins: -popup.padding
      color: Commons.Color.popups.background

      MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: function(w) { w.accepted = true } }

      Item {
        id: sHeader
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: popup.padding
        height: Style.space(40)

        Button {
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          text: "‹  Back"
          foreground: root.bar.foreground
          onClicked: root.settingsOpen = false
        }

        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: "Settings"
          color: root.bar.foreground
          font.family: root.bar.fontFamily
          font.pixelSize: Style.font.subtitle
          font.bold: true
        }

        Button {
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          text: "Reset"
          tooltipText: "Reset every option to its default"
          foreground: root.bar.foreground
          onClicked: root.resetSettings()
        }
      }

      Flickable {
        anchors.top: sHeader.bottom
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: popup.padding
        anchors.rightMargin: popup.padding
        anchors.bottomMargin: popup.padding
        contentHeight: sCol.implicitHeight
        clip: true
        flickableDirection: Flickable.VerticalFlick
        boundsBehavior: Flickable.StopAtBounds

        Column {
          id: sCol
          width: parent.width

          Repeater {
            model: root.settingDefs

            Column {
              id: sRow
              required property var modelData
              required property int index
              readonly property var cur: root.setting(modelData.key, modelData.def)
              readonly property bool groupStart: index === 0 || root.settingDefs[index - 1].group !== modelData.group
              width: sCol.width

              Text {
                visible: sRow.groupStart
                topPadding: sRow.index === 0 ? 0 : Style.space(12)
                bottomPadding: Style.space(4)
                textFormat: Text.PlainText
                text: sRow.modelData.group.toUpperCase()
                color: root.tint
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
              }

              // Toggle row
              Item {
                visible: sRow.modelData.type === "bool"
                width: parent.width
                height: visible ? Style.space(36) : 0

                Text {
                  anchors.left: parent.left
                  anchors.right: sw.left
                  anchors.rightMargin: Style.space(8)
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  elide: Text.ElideRight
                  text: sRow.modelData.label
                  color: root.bar.foreground
                  font.family: root.bar.fontFamily
                  font.pixelSize: Style.font.body
                }
                ToggleSwitch {
                  id: sw
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  checked: sRow.cur === true
                  foreground: root.bar.foreground
                  accent: root.tint
                  interactive: false
                }
                MouseArea {
                  anchors.fill: parent
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.setSetting(sRow.modelData.key, !(sRow.cur === true))
                }
              }

              // Number row
              Item {
                visible: sRow.modelData.type === "int"
                width: parent.width
                height: visible ? Style.space(36) : 0

                Text {
                  anchors.left: parent.left
                  anchors.right: stepper.left
                  anchors.rightMargin: Style.space(8)
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  elide: Text.ElideRight
                  text: sRow.modelData.label
                  color: root.bar.foreground
                  font.family: root.bar.fontFamily
                  font.pixelSize: Style.font.body
                }
                Row {
                  id: stepper
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.space(2)

                  Button {
                    text: "−"
                    foreground: root.bar.foreground
                    implicitWidth: Style.space(32)
                    onClicked: root.setSetting(sRow.modelData.key, Math.max(sRow.modelData.min, Number(sRow.cur) - sRow.modelData.step))
                  }
                  Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Style.space(44)
                    horizontalAlignment: Text.AlignHCenter
                    textFormat: Text.PlainText
                    text: String(sRow.cur)
                    color: root.tint
                    font.family: root.bar.fontFamily
                    font.pixelSize: Style.font.body
                    font.bold: true
                  }
                  Button {
                    text: "+"
                    foreground: root.bar.foreground
                    implicitWidth: Style.space(32)
                    onClicked: root.setSetting(sRow.modelData.key, Math.min(sRow.modelData.max, Number(sRow.cur) + sRow.modelData.step))
                  }
                }
              }

              // Choice row: label above, every option visible
              Column {
                visible: sRow.modelData.type === "enum"
                width: parent.width
                spacing: Style.space(4)
                bottomPadding: Style.space(4)

                Text {
                  textFormat: Text.PlainText
                  topPadding: Style.space(4)
                  text: sRow.modelData.label
                  color: root.bar.foreground
                  font.family: root.bar.fontFamily
                  font.pixelSize: Style.font.body
                }
                Row {
                  width: parent.width
                  spacing: Style.space(4)

                  Repeater {
                    model: sRow.modelData.options || []
                    Button {
                      required property string modelData
                      width: (parent.width - (parent.children.length - 2) * Style.space(4)) / Math.max(1, (sRow.modelData.options || []).length)
                      text: modelData
                      active: String(sRow.cur) === modelData
                      bordered: true
                      foreground: root.bar.foreground
                      onClicked: root.setSetting(sRow.modelData.key, modelData)
                    }
                  }
                }
              }
            }
          }
        }
      }
    }

    Image {
      id: backdrop
      anchors.fill: parent
      anchors.margins: -popup.padding
      visible: root.blurBackdrop && root.artUrl !== ""
      source: root.blurBackdrop ? root.artUrl : ""
      fillMode: Image.PreserveAspectCrop
      asynchronous: true
      opacity: 0.35
      layer.enabled: visible
      layer.effect: MultiEffect { blurEnabled: true; blur: 1.0; blurMax: 48; autoPaddingEnabled: false }
    }

    Column {
      id: column
      anchors.fill: parent
      spacing: Style.space(10)

      Row {
        spacing: Style.space(10)
        width: parent.width

        BorderSurface {
          width: Style.space(64)
          height: Style.space(64)
          radius: Style.spacing.labelGap
          color: Style.normalFillFor(root.bar.foreground, Commons.Color.accent)
          borderSpec: Border.controlSpec("normal", root.bar.foreground, Commons.Color.accent)

          Image {
            anchors.fill: parent
            anchors.margins: Style.space(2)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            source: root.activePlayer && root.activePlayer.trackArtUrl ? root.activePlayer.trackArtUrl : ""
            visible: source !== ""
          }

          Text {
            anchors.centerIn: parent
            visible: !root.activePlayer || !root.activePlayer.trackArtUrl
            text: "󰝚"
            color: root.bar.foreground
            font.family: root.bar.fontFamily
            font.pixelSize: Style.font.displayLarge
          }
        }

        Column {
          spacing: Style.space(4)
          width: parent.width - Style.space(74)

          Text {
            textFormat: Text.PlainText
            text: root.title || "Nothing playing"
            color: root.bar.foreground
            font.family: root.bar.fontFamily
            font.pixelSize: Style.font.subtitle
            font.bold: true
            elide: Text.ElideRight
            width: parent.width
          }

          Text {
            textFormat: Text.PlainText
            text: root.artist
            color: Qt.darker(root.bar.foreground, 1.3)
            font.family: root.bar.fontFamily
            font.pixelSize: Style.font.bodySmall
            elide: Text.ElideRight
            width: parent.width
            visible: text !== ""
          }

          Text {
            textFormat: Text.PlainText
            text: root.activePlayer && root.activePlayer.trackAlbum ? root.activePlayer.trackAlbum : root.activeSite
            color: Qt.darker(root.bar.foreground, 1.6)
            font.family: root.bar.fontFamily
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight
            width: parent.width
            visible: text !== ""
          }
        }
      }

      Row {
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: Style.space(4)

        Button {
          visible: root.skipSeconds > 0 && !!root.activePlayer && root.activePlayer.canSeek
          iconText: "󰑟"
          anchors.verticalCenter: parent.verticalCenter
          implicitWidth: Style.space(40)
          implicitHeight: Style.space(36)
          iconSize: Style.font.icon * 1.2
          tooltipText: "Back " + root.skipSeconds + " seconds"
          foreground: root.bar.foreground
          horizontalPadding: Style.spacing.controlPaddingX
          verticalPadding: Style.spacing.controlPaddingY
          onClicked: root.seekBy(-root.skipSeconds)
        }

        Button {
          iconText: "󰒮"
          anchors.verticalCenter: parent.verticalCenter
          implicitWidth: Style.space(40)
          implicitHeight: Style.space(36)
          foreground: root.bar.foreground
          horizontalPadding: Style.spacing.controlPaddingX
          verticalPadding: Style.spacing.controlPaddingY
          enabled: root.activePlayer && root.activePlayer.canGoPrevious
          opacity: enabled ? 1.0 : 0.4
          onClicked: if (root.mediaService) root.mediaService.runAction("previous", false, root.mediaService.playerKey(root.activePlayer))
        }

        Button {
          iconText: root.activePlayer && root.activePlayer.isPlaying ? "󰏤" : "󰐊"
          foreground: root.bar.foreground
          horizontalPadding: Style.spacing.panelGap
          verticalPadding: Style.spacing.controlPaddingY
          iconSize: Style.font.iconLarge
          anchors.verticalCenter: parent.verticalCenter
          implicitWidth: Style.space(48)
          implicitHeight: Style.space(40)
          enabled: root.activePlayer && (root.activePlayer.canTogglePlaying || root.activePlayer.canPlay || root.activePlayer.canPause)
          opacity: enabled ? 1.0 : 0.4
          onClicked: if (root.mediaService) root.mediaService.runAction("playPause", false, root.mediaService.playerKey(root.activePlayer))
        }

        Button {
          iconText: "󰒭"
          anchors.verticalCenter: parent.verticalCenter
          implicitWidth: Style.space(40)
          implicitHeight: Style.space(36)
          foreground: root.bar.foreground
          horizontalPadding: Style.spacing.controlPaddingX
          verticalPadding: Style.spacing.controlPaddingY
          enabled: root.activePlayer && root.activePlayer.canGoNext
          opacity: enabled ? 1.0 : 0.4
          onClicked: if (root.mediaService) root.mediaService.runAction("next", false, root.mediaService.playerKey(root.activePlayer))
        }

        Button {
          visible: root.skipSeconds > 0 && !!root.activePlayer && root.activePlayer.canSeek
          iconText: "󰈑"
          anchors.verticalCenter: parent.verticalCenter
          implicitWidth: Style.space(40)
          implicitHeight: Style.space(36)
          iconSize: Style.font.icon * 1.2
          tooltipText: "Forward " + root.skipSeconds + " seconds"
          foreground: root.bar.foreground
          horizontalPadding: Style.spacing.controlPaddingX
          verticalPadding: Style.spacing.controlPaddingY
          onClicked: root.seekBy(root.skipSeconds)
        }
      }

      Column {
        width: parent.width
        spacing: Style.space(2)
        visible: root.showProgress && root.canShowProgress

        PanelSlider {
          id: seekSlider
          width: parent.width
          bar: root.bar
          fillColor: root.tint
          knobColor: root.tint
          minimum: 0
          maximum: root.canShowProgress ? root.activePlayer.length : 1
          value: root.activePlayer ? root.activePlayer.position : 0
          enabled: !!root.activePlayer && root.activePlayer.canSeek
          opacity: enabled ? 1.0 : 0.5
          onReleased: function(v) {
            if (!root.activePlayer || !root.activePlayer.canSeek) return
            root.activePlayer.position = v
            root.activePlayer.positionChanged()
          }
        }

        Item {
          width: parent.width
          height: elapsedText.implicitHeight

          Text {
            id: elapsedText
            textFormat: Text.PlainText
            text: root.fmtTime(seekSlider.dragging ? seekSlider.liveValue : seekSlider.value)
            color: Qt.darker(root.bar.foreground, 1.4)
            font.family: root.bar.fontFamily
            font.pixelSize: Style.font.caption
          }

          Text {
            textFormat: Text.PlainText
            anchors.right: parent.right
            text: root.fmtTime(seekSlider.maximum)
            color: Qt.darker(root.bar.foreground, 1.4)
            font.family: root.bar.fontFamily
            font.pixelSize: Style.font.caption
          }
        }
      }

      Row {
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: Style.space(56)
        visible: root.showShuffleRepeat && (root.canShuffle || root.canLoop)

        Button {
          visible: root.canShuffle
          iconText: root.activePlayer && root.activePlayer.shuffle ? "󰒟" : "󰒞"
          implicitWidth: Style.space(40)
          implicitHeight: Style.space(30)
          foreground: root.bar.foreground
          horizontalPadding: Style.spacing.controlPaddingX
          verticalPadding: Style.spacing.controlPaddingY
          opacity: root.activePlayer && root.activePlayer.shuffle ? 1.0 : 0.5
          onClicked: if (root.activePlayer) root.activePlayer.shuffle = !root.activePlayer.shuffle
        }

        Button {
          visible: root.canLoop
          implicitWidth: Style.space(40)
          implicitHeight: Style.space(30)
          iconText: !root.activePlayer || root.activePlayer.loopState === MprisLoopState.None ? "󰑗"
            : root.activePlayer.loopState === MprisLoopState.Track ? "󰑘" : "󰑖"
          foreground: root.bar.foreground
          horizontalPadding: Style.spacing.controlPaddingX
          verticalPadding: Style.spacing.controlPaddingY
          opacity: root.activePlayer && root.activePlayer.loopState !== MprisLoopState.None ? 1.0 : 0.5
          onClicked: {
            var p = root.activePlayer
            if (!p) return
            // off -> playlist -> track -> off
            p.loopState = p.loopState === MprisLoopState.None ? MprisLoopState.Playlist
              : p.loopState === MprisLoopState.Playlist ? MprisLoopState.Track : MprisLoopState.None
          }
        }
      }

      Row {
        width: parent.width
        spacing: Style.space(8)
        visible: root.showVolume && !!root.activePlayer && root.activePlayer.volumeSupported

        Text {
          textFormat: Text.PlainText
          anchors.verticalCenter: parent.verticalCenter
          text: root.activePlayer && root.activePlayer.volume <= 0.001 ? "󰝟" : "󰕾"
          width: Style.space(22)
          color: root.bar.foreground
          font.family: root.bar.fontFamily
          font.pixelSize: Style.font.body

          MouseArea {
            anchors.fill: parent
            enabled: root.showMute
            cursorShape: root.showMute ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: root.toggleMute()
          }
        }

        PanelSlider {
          width: parent.width - Style.space(22) - Style.space(8)
          anchors.verticalCenter: parent.verticalCenter
          bar: root.bar
          fillColor: root.tint
          knobColor: root.tint
          minimum: 0
          maximum: 1
          step: 0.05
          value: root.activePlayer ? root.activePlayer.volume : 0
          onMoved: function(v) { if (root.activePlayer) root.activePlayer.volume = v }
        }
      }

      Row {
        id: viz
        width: parent.width
        height: Style.space(36)
        spacing: Style.space(2)
        visible: root.vizActive && root.vizBars.length > 0

        Repeater {
          model: root.vizBars.length
          Rectangle {
            required property int index
            width: (viz.width - (root.vizBars.length - 1) * viz.spacing) / Math.max(1, root.vizBars.length)
            height: Math.max(2, viz.height * (root.vizBars[index] || 0) / 100)
            anchors.bottom: parent.bottom
            radius: Math.min(width / 2, 2)
            color: root.tint
            opacity: 0.8
          }
        }
      }

      Column {
        width: parent.width
        spacing: Style.space(2)
        visible: root.showLyrics && (root.lyricsState === "ok" || root.lyricsState === "loading" || root.lyricsState === "none")

        Text {
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          textFormat: Text.PlainText
          elide: Text.ElideRight
          visible: root.lyricsState === "ok"
          text: root.lyricIndex > 0 ? root.lyricLines[root.lyricIndex - 1].text : ""
          color: Qt.darker(root.bar.foreground, 1.8)
          font.family: root.bar.fontFamily
          font.pixelSize: Style.font.caption
        }
        Text {
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          textFormat: Text.PlainText
          wrapMode: Text.WordWrap
          maximumLineCount: 2
          elide: Text.ElideRight
          text: root.lyricsState === "loading" ? "Loading lyrics…"
            : root.lyricsState === "none" ? "No synced lyrics found"
            : (root.lyricIndex >= 0 ? root.lyricLines[root.lyricIndex].text : "♪")
          color: root.lyricsState === "ok" ? root.bar.foreground : Qt.darker(root.bar.foreground, 1.6)
          font.family: root.bar.fontFamily
          font.pixelSize: root.lyricsState === "ok" ? Style.font.body : Style.font.caption
          font.bold: root.lyricsState === "ok"
        }
        Text {
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          textFormat: Text.PlainText
          elide: Text.ElideRight
          visible: root.lyricsState === "ok"
          text: root.lyricIndex + 1 < root.lyricLines.length ? root.lyricLines[root.lyricIndex + 1].text : ""
          color: Qt.darker(root.bar.foreground, 1.8)
          font.family: root.bar.fontFamily
          font.pixelSize: Style.font.caption
        }
      }

      Column {
        width: parent.width
        spacing: Style.space(4)
        visible: root.showQueue && root.queueTracks.length > 0

        Button {
          width: parent.width
          text: "Queue (" + root.queueTracks.length + ")"
          iconText: root.queueOpen ? "󰅀" : "󰅂"
          foreground: root.bar.foreground
          leftAlign: true
          onClicked: root.queueOpen = !root.queueOpen
        }

        Flickable {
          visible: root.queueOpen
          width: parent.width
          height: Math.min(Style.space(150), queueColumn.implicitHeight)
          contentHeight: queueColumn.implicitHeight
          clip: true

          Column {
            id: queueColumn
            width: parent.width
            Repeater {
              model: root.queueTracks
              Item {
                required property var modelData
                width: queueColumn.width
                height: Style.space(26)
                readonly property bool current: modelData.id !== "" && modelData.id === root.currentTrackId

                Text {
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  elide: Text.ElideRight
                  text: modelData.title + (modelData.artist ? "  ·  " + modelData.artist : "")
                  color: current ? root.tint : Qt.darker(root.bar.foreground, 1.3)
                  font.family: root.bar.fontFamily
                  font.pixelSize: Style.font.bodySmall
                  font.bold: current
                }
                MouseArea {
                  anchors.fill: parent
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.goToTrack(modelData.id)
                }
              }
            }
          }
        }
      }

      Item {
        width: parent.width
        height: gearButton.implicitHeight

        Button {
          id: fullscreenButton
          visible: root.showFullscreen
          anchors.right: gearButton.left
          anchors.rightMargin: Style.space(4)
          iconText: "󰊓"
          tooltipText: "Full screen"
          foreground: root.bar.foreground
          horizontalPadding: Style.spacing.controlPaddingX
          verticalPadding: Style.spacing.controlPaddingY
          onClicked: root.openFullscreen()
        }

        Button {
          id: gearButton
          anchors.right: parent.right
          iconText: "󰒓"
          tooltipText: "Widget settings"
          active: root.settingsOpen
          foreground: root.bar.foreground
          horizontalPadding: Style.spacing.controlPaddingX
          verticalPadding: Style.spacing.controlPaddingY
          onClicked: root.settingsOpen = !root.settingsOpen
        }
      }

      PanelSeparator {
        visible: root.sourcePlayers.length > 1
        foreground: root.bar.foreground
      }

      Column {
        id: sourceList
        visible: root.sourcePlayers.length > 1
        width: parent.width
        spacing: Style.space(4)

        Repeater {
          model: root.sourcePlayers

          BorderSurface {
            id: sourceRow
            required property var modelData

            readonly property var player: modelData
            readonly property bool selected: root.activePlayer && player
              && root.mediaService.playerKey(root.activePlayer) === root.mediaService.playerKey(player)
            readonly property string sourceTitle: player ? (player.trackTitle || player.identity || player.desktopEntry || "Media source") : "Media source"
            readonly property string sourceSite: root.siteAware ? root.siteName(player) : ""
            readonly property string sourceDetail: (player && player.trackArtist ? player.trackArtist : (player && player.identity ? player.identity : "")) + (sourceSite ? "  ·  " + sourceSite : "")

            width: sourceList.width
            height: sourceInner.implicitHeight + Style.space(10)
            radius: Style.spacing.labelGap
            color: selected ? Style.selectedFillFor(root.bar.foreground, Commons.Color.accent) : "transparent"
            borderSpec: selected ? Border.controlSpec("normal", root.bar.foreground, Commons.Color.accent) : Border.none()

            Row {
              id: sourceInner
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              anchors.leftMargin: sourceRow.borderLeft + Style.space(8)
              anchors.rightMargin: sourceRow.borderRight + Style.space(8)
              spacing: Style.space(8)

              Text {
                textFormat: Text.PlainText
                text: sourceRow.player && sourceRow.player.isPlaying ? "󰏤" : "󰐊"
                color: root.bar.foreground
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.body
                width: Style.space(18)
                horizontalAlignment: Text.AlignHCenter
                anchors.verticalCenter: parent.verticalCenter
              }

              Column {
                width: parent.width - Style.space(26)
                spacing: Style.space(1)
                anchors.verticalCenter: parent.verticalCenter

                Text {
                  textFormat: Text.PlainText
                  text: sourceRow.sourceTitle
                  color: root.bar.foreground
                  font.family: root.bar.fontFamily
                  font.pixelSize: Style.font.bodySmall
                  font.bold: sourceRow.selected
                  elide: Text.ElideRight
                  width: parent.width
                }

                Text {
                  textFormat: Text.PlainText
                  text: sourceRow.sourceDetail
                  color: Qt.darker(root.bar.foreground, 1.5)
                  font.family: root.bar.fontFamily
                  font.pixelSize: Style.font.caption
                  elide: Text.ElideRight
                  width: parent.width
                  visible: text !== ""
                }
              }
            }

            MouseArea {
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: if (root.mediaService) root.mediaService.selectPlayer(root.mediaService.playerKey(sourceRow.player))
            }
          }
        }
      }
    }
  }
}
