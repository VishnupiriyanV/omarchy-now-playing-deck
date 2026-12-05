import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import Quickshell.Services.Mpris
import QtQuick
import QtQuick.Effects
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Lyrics.js" as Lyrics

// Full-screen now-playing view. Esc or the close button always dismisses it.
Item {
  id: root

  property string omarchyPath: Quickshell.env("OMARCHY_PATH")
  property var shell: null
  property var manifest: null
  property bool opened: false
  property bool showLyricsFs: true
  // "cava": real spectrum, "animated": decorative, "off": hidden. Press V to cycle.
  property string vizMode: "cava"
  function cycleViz() { vizMode = vizMode === "cava" ? "animated" : (vizMode === "animated" ? "off" : "cava") }

  // ---- Player selection: prefer the plugin's own service, else any MPRIS player ----
  readonly property var mediaService: shell && typeof shell.serviceFor === "function" ? shell.serviceFor("vishnupiriyanv.now-playing-deck") : null
  readonly property var players: Mpris.players ? Mpris.players.values : []
  function pickFallback() {
    var best = null
    for (var i = 0; i < players.length; i++) {
      var p = players[i]
      if (!p) continue
      if (p.isPlaying) return p
      if (!best && p.trackTitle) best = p
    }
    return best
  }
  readonly property var player: mediaService && mediaService.activePlayer ? mediaService.activePlayer : pickFallback()

  readonly property string title: player ? (player.trackTitle || "") : ""
  readonly property string artist: player ? (player.trackArtist || "") : ""
  readonly property string album: player && player.trackAlbum ? player.trackAlbum : ""
  readonly property string artUrl: player && player.trackArtUrl ? String(player.trackArtUrl) : ""
  readonly property bool playing: !!player && player.isPlaying
  readonly property bool canSeekNow: !!player && player.canSeek && player.positionSupported && player.lengthSupported && player.length > 0
  readonly property color accent: Commons.Color.accent
  readonly property color fg: Commons.Color.foreground
  readonly property string fontFamily: Style.font.family

  function fmtTime(sec) {
    var t = Math.max(0, Math.floor(sec || 0))
    var s = t % 60
    return Math.floor(t / 60) + ":" + (s < 10 ? "0" : "") + s
  }

  // ---- Open / close ----
  function open(payloadJson) {
    root.opened = true
    root.updateLayout()
    root.loadLyrics()
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }
  function close() { root.opened = false }
  function dismiss() {
    root.opened = false
    if (root.shell && typeof root.shell.hide === "function")
      root.shell.hide((root.manifest && root.manifest.id) || "vishnupiriyanv.now-playing-deck")
  }
  function toggle() {
    if (root.opened) root.dismiss()
    else root.open("{}")
  }

  // ---- Player actions (all guarded by what the player supports) ----
  function togglePlay() { if (player && (player.canTogglePlaying || player.canPlay || player.canPause)) player.togglePlaying() }
  function nextTrack() { if (player && player.canGoNext) player.next() }
  function prevTrack() { if (player && player.canGoPrevious) player.previous() }
  function seekBy(sec) {
    var p = player
    if (!p || !p.canSeek || !p.positionSupported) return
    var target = p.position + sec
    if (p.lengthSupported && p.length > 0) target = Math.min(target, p.length - 0.5)
    p.position = Math.max(0, target)
    p.positionChanged()
  }
  function adjustVolume(delta) {
    if (!player || !player.volumeSupported) return
    player.volume = Math.max(0, Math.min(1, player.volume + delta))
  }
  property real mutedRestore: 0.5
  function toggleMute() {
    var p = player
    if (!p || !p.volumeSupported) return
    if (p.volume > 0.001) { mutedRestore = p.volume; p.volume = 0 }
    else p.volume = mutedRestore > 0.001 ? mutedRestore : 0.5
  }
  function toggleShuffle() { if (player && player.shuffleSupported && player.canControl) player.shuffle = !player.shuffle }
  function cycleRepeat() {
    var p = player
    if (!p || !p.loopSupported || !p.canControl) return
    p.loopState = p.loopState === MprisLoopState.None ? MprisLoopState.Playlist
      : p.loopState === MprisLoopState.Playlist ? MprisLoopState.Track : MprisLoopState.None
  }

  // ---- Lyrics ----
  property var lyricLines: []
  property string lyricsState: "idle"   // idle | loading | ok | none
  property string lyricsKey: ""
  function loadLyrics() {
    if (!player || !title) return
    var key = title + "|" + artist
    if (key === lyricsKey) return
    lyricsKey = key
    lyricLines = []
    lyricsState = "loading"
    var dur = player.lengthSupported ? player.length : 0
    lyricsLoader.load(title, artist, dur, key)
  }
  LyricsLoader {
    id: lyricsLoader
    onResult: function(key, lines) {
      if (key !== root.lyricsKey) return
      root.lyricLines = lines
      root.lyricsState = lines.length ? "ok" : "none"
    }
  }
  ArtLoader {
    id: art
    tag: "full"
    url: root.artUrl
  }
  onTitleChanged: if (opened) loadLyrics()
  // Nothing stays in flight while the view is closed.
  onOpenedChanged: if (!opened) { lyricsLoader.cancel(); lyricsKey = ""; if (lyricsState === "loading") lyricsState = "idle" }

  // Centered layout (cover on top, text below) when there are no lyrics to show.
  property bool centeredLayout: false
  function updateLayout() {
    if (!showLyricsFs || lyricsState === "none") centeredLayout = true
    else if (lyricsState === "ok") centeredLayout = false
  }
  onLyricsStateChanged: updateLayout()
  onShowLyricsFsChanged: updateLayout()

  readonly property int lyricIndex: {
    var pos = player ? player.position : 0
    var idx = -1
    for (var i = 0; i < lyricLines.length; i++) {
      if (lyricLines[i].t <= pos + 0.3) idx = i
      else break
    }
    return idx
  }
  function lyricAt(i) { return i >= 0 && i < lyricLines.length ? lyricLines[i].text : "" }

  // ---- Timers ----
  Timer {
    interval: 500
    repeat: true
    running: root.opened && root.playing
    onTriggered: if (root.player) root.player.positionChanged()
  }

  property real vizPhase: 0
  property var vizBars: []
  Timer {
    interval: 70
    repeat: true
    running: root.opened && root.playing && root.vizMode === "animated"
    onTriggered: {
      root.vizPhase += 0.2
      var out = []
      for (var i = 0; i < 56; i++) {
        var a = Math.sin(root.vizPhase * (0.9 + (i % 5) * 0.23) + i * 0.7)
        var b = Math.sin(root.vizPhase * 0.55 + i * 1.3)
        out.push(Math.round(Math.max(6, Math.min(100, 48 + 34 * a + 14 * b))))
      }
      root.vizBars = out
    }
  }

  // Real spectrum. Runs only while the overlay is open and playing. The stream is named like
  // the shell's own so capture-start notifiers treat it as internal; it records the output
  // monitor, never the microphone (Omarchy's mic icon will still light up while it runs).
  Process {
    id: cavaProc
    command: ["sh", "-c", "f=$(mktemp \"${XDG_RUNTIME_DIR:-/tmp}/now-playing-deck-cava.XXXXXX\") || exit 1; printf '[general]\\nbars = 56\\nframerate = 30\\n[output]\\nmethod = raw\\nraw_target = /dev/stdout\\ndata_format = ascii\\nascii_max_range = 100\\nbar_delimiter = 59\\nframe_delimiter = 10\\n' > \"$f\" && exec 3<\"$f\" && rm -f \"$f\" && exec cava -p /dev/fd/3"]
    running: root.opened && root.playing && root.vizMode === "cava"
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

  PanelWindow {
    id: panel
    visible: root.opened
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    WlrLayershell.namespace: "now-playing-deck-fullscreen"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    exclusionMode: ExclusionMode.Ignore

    Rectangle {
      anchors.fill: parent
      color: Commons.Color.background
    }

    Image {
      anchors.fill: parent
      source: art.source
      sourceSize: Qt.size(640, 640)
      fillMode: Image.PreserveAspectCrop
      asynchronous: true
      opacity: 0.4
      visible: art.source !== ""
      layer.enabled: visible
      layer.effect: MultiEffect { blurEnabled: true; blur: 1.0; blurMax: 64; autoPaddingEnabled: false }
    }

    Rectangle {
      anchors.fill: parent
      color: "#000000"
      opacity: 0.35
    }

    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: function(w) { w.accepted = true } }

    Item {
      id: keyCatcher
      anchors.fill: parent
      focus: true
      Keys.priority: Keys.BeforeItem
      Keys.onPressed: function(event) {
        var shift = (event.modifiers & Qt.ShiftModifier) !== 0
        switch (event.key) {
        case Qt.Key_Escape:
        case Qt.Key_Q: root.dismiss(); break
        case Qt.Key_Space: root.togglePlay(); break
        case Qt.Key_Right: if (shift) root.nextTrack(); else root.seekBy(10); break
        case Qt.Key_Left: if (shift) root.prevTrack(); else root.seekBy(-10); break
        case Qt.Key_N: root.nextTrack(); break
        case Qt.Key_P: root.prevTrack(); break
        case Qt.Key_Up: root.adjustVolume(0.05); break
        case Qt.Key_Down: root.adjustVolume(-0.05); break
        case Qt.Key_M: root.toggleMute(); break
        case Qt.Key_S: root.toggleShuffle(); break
        case Qt.Key_R: root.cycleRepeat(); break
        case Qt.Key_L: root.showLyricsFs = !root.showLyricsFs; break
        case Qt.Key_V: root.cycleViz(); break
        default: return
        }
        event.accepted = true
      }
    }

    // ---- Content ----
    Item {
      id: stage
      anchors.fill: parent
      anchors.margins: Style.space(56)

      Button {
        id: closeButton
        anchors.top: parent.top
        anchors.right: parent.right
        iconText: "󰅖"
        iconSize: Style.space(26)
        tooltipText: "Close (Esc)"
        foreground: root.fg
        horizontalPadding: Style.space(14)
        verticalPadding: Style.space(10)
        onClicked: root.dismiss()
      }

      // Cover + text + lyrics
      Item {
        id: main
        anchors.top: closeButton.bottom
        anchors.topMargin: Style.space(8)
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: controls.top
        anchors.bottomMargin: Style.space(24)

        readonly property real coverSize: root.centeredLayout
          ? Math.max(Style.space(120), Math.min(height - textCol.implicitHeight - Style.space(32), width * 0.42))
          : Math.min(height, width * 0.36)

        Rectangle {
          id: cover
          width: main.coverSize
          height: main.coverSize
          x: root.centeredLayout ? (main.width - width) / 2 : 0
          y: root.centeredLayout
            ? Math.max(0, (main.height - (height + Style.space(32) + textCol.implicitHeight)) / 2)
            : (main.height - height) / 2
          Behavior on x { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
          Behavior on y { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
          Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
          Behavior on height { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
          color: Qt.rgba(1, 1, 1, 0.06)
          radius: Style.cornerRadius

          Image {
            anchors.fill: parent
            source: art.source
            sourceSize: Qt.size(1024, 1024)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            visible: art.source !== ""
          }
          Text {
            anchors.centerIn: parent
            visible: art.source === ""
            text: "󰝚"
            color: root.fg
            font.family: root.fontFamily
            font.pixelSize: main.coverSize * 0.4
          }
        }

        Column {
          id: textCol
          x: root.centeredLayout ? 0 : main.coverSize + Style.space(48)
          y: root.centeredLayout ? cover.y + cover.height + Style.space(32) : (main.height - implicitHeight) / 2
          width: root.centeredLayout ? main.width : main.width - main.coverSize - Style.space(48)
          spacing: Style.space(6)
          Behavior on x { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
          Behavior on y { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: root.title || "Nothing playing"
            horizontalAlignment: root.centeredLayout ? Text.AlignHCenter : Text.AlignLeft
            color: root.fg
            font.family: root.fontFamily
            font.pixelSize: Style.space(42)
            font.bold: true
            elide: Text.ElideRight
          }
          Text {
            width: parent.width
            visible: root.artist !== ""
            textFormat: Text.PlainText
            text: root.artist
            horizontalAlignment: root.centeredLayout ? Text.AlignHCenter : Text.AlignLeft
            color: Qt.darker(root.fg, 1.2)
            font.family: root.fontFamily
            font.pixelSize: Style.space(24)
            elide: Text.ElideRight
          }
          Text {
            width: parent.width
            visible: root.album !== ""
            textFormat: Text.PlainText
            text: root.album
            horizontalAlignment: root.centeredLayout ? Text.AlignHCenter : Text.AlignLeft
            color: Qt.darker(root.fg, 1.6)
            font.family: root.fontFamily
            font.pixelSize: Style.space(18)
            elide: Text.ElideRight
          }

          Item { width: 1; height: root.centeredLayout ? 0 : Style.space(28) }

          // Synced lyrics
          Column {
            width: parent.width
            spacing: Style.space(10)
            visible: root.showLyricsFs && root.lyricsState === "ok"

            Text {
              width: parent.width; elide: Text.ElideRight; textFormat: Text.PlainText
              text: root.lyricAt(root.lyricIndex - 2)
              color: Qt.darker(root.fg, 2.4); font.family: root.fontFamily; font.pixelSize: Style.space(18)
            }
            Text {
              width: parent.width; elide: Text.ElideRight; textFormat: Text.PlainText
              text: root.lyricAt(root.lyricIndex - 1)
              color: Qt.darker(root.fg, 1.9); font.family: root.fontFamily; font.pixelSize: Style.space(22)
            }
            Text {
              width: parent.width; wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight; textFormat: Text.PlainText
              text: root.lyricIndex >= 0 ? root.lyricAt(root.lyricIndex) : "♪"
              color: root.accent; font.family: root.fontFamily; font.pixelSize: Style.space(34); font.bold: true
            }
            Text {
              width: parent.width; elide: Text.ElideRight; textFormat: Text.PlainText
              text: root.lyricAt(root.lyricIndex + 1)
              color: Qt.darker(root.fg, 1.5); font.family: root.fontFamily; font.pixelSize: Style.space(22)
            }
            Text {
              width: parent.width; elide: Text.ElideRight; textFormat: Text.PlainText
              text: root.lyricAt(root.lyricIndex + 2)
              color: Qt.darker(root.fg, 2.2); font.family: root.fontFamily; font.pixelSize: Style.space(18)
            }
          }

          Text {
            visible: root.showLyricsFs && (root.lyricsState === "loading" || root.lyricsState === "none")
            textFormat: Text.PlainText
            width: parent.width
            horizontalAlignment: root.centeredLayout ? Text.AlignHCenter : Text.AlignLeft
            text: root.lyricsState === "loading" ? "Loading lyrics…" : "No synced lyrics found"
            color: Qt.darker(root.fg, 1.8)
            font.family: root.fontFamily
            font.pixelSize: Style.space(18)
          }
        }
      }

      // Visualizer + seek + transport + volume
      Column {
        id: controls
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        spacing: Style.space(14)

        Row {
          id: viz
          width: parent.width
          height: Style.space(70)
          spacing: Style.space(3)
          visible: root.vizMode !== "off" && root.playing && root.vizBars.length > 0

          Repeater {
            model: root.vizBars.length
            Rectangle {
              required property int index
              width: (viz.width - (root.vizBars.length - 1) * viz.spacing) / Math.max(1, root.vizBars.length)
              height: Math.max(3, viz.height * (root.vizBars[index] || 0) / 100)
              anchors.bottom: parent.bottom
              radius: Math.min(width / 2, 3)
              color: root.accent
              opacity: 0.75
            }
          }
        }

        Column {
          width: parent.width
          spacing: Style.space(2)
          visible: root.canSeekNow || (!!root.player && root.player.lengthSupported)

          PanelSlider {
            id: seek
            width: parent.width
            minimum: 0
            maximum: root.player && root.player.lengthSupported && root.player.length > 0 ? root.player.length : 1
            value: root.player ? root.player.position : 0
            trackColor: Qt.rgba(1, 1, 1, 0.18)
            fillColor: root.accent
            knobColor: root.accent
            enabled: root.canSeekNow
            onReleased: function(v) {
              if (!root.canSeekNow) return
              root.player.position = v
              root.player.positionChanged()
            }
          }

          Item {
            width: parent.width
            height: elapsed.implicitHeight
            Text {
              id: elapsed
              textFormat: Text.PlainText
              text: root.fmtTime(seek.dragging ? seek.liveValue : seek.value)
              color: Qt.darker(root.fg, 1.4); font.family: root.fontFamily; font.pixelSize: Style.space(15)
            }
            Text {
              anchors.right: parent.right
              textFormat: Text.PlainText
              text: root.fmtTime(seek.maximum)
              color: Qt.darker(root.fg, 1.4); font.family: root.fontFamily; font.pixelSize: Style.space(15)
            }
          }
        }

        Item {
          width: parent.width
          height: Style.space(56)

          // Centered transport
          Row {
            anchors.centerIn: parent
            spacing: Style.space(8)

            Button {
              anchors.verticalCenter: parent.verticalCenter
              iconText: "󰑟"; iconSize: Style.space(24)
              implicitWidth: Style.space(56); implicitHeight: Style.space(48)
              tooltipText: "Back 10 seconds (←)"
              foreground: root.fg
              enabled: !!root.player && root.player.canSeek; opacity: enabled ? 1 : 0.4
              onClicked: root.seekBy(-10)
            }
            Button {
              anchors.verticalCenter: parent.verticalCenter
              iconText: "󰒮"; iconSize: Style.space(26)
              implicitWidth: Style.space(56); implicitHeight: Style.space(48)
              tooltipText: "Previous (Shift+←)"
              foreground: root.fg
              enabled: !!root.player && root.player.canGoPrevious; opacity: enabled ? 1 : 0.4
              onClicked: root.prevTrack()
            }
            Button {
              anchors.verticalCenter: parent.verticalCenter
              iconText: root.playing ? "󰏤" : "󰐊"; iconSize: Style.space(38)
              implicitWidth: Style.space(72); implicitHeight: Style.space(56)
              tooltipText: "Play / pause (Space)"
              foreground: root.fg
              onClicked: root.togglePlay()
            }
            Button {
              anchors.verticalCenter: parent.verticalCenter
              iconText: "󰒭"; iconSize: Style.space(26)
              implicitWidth: Style.space(56); implicitHeight: Style.space(48)
              tooltipText: "Next (Shift+→)"
              foreground: root.fg
              enabled: !!root.player && root.player.canGoNext; opacity: enabled ? 1 : 0.4
              onClicked: root.nextTrack()
            }
            Button {
              anchors.verticalCenter: parent.verticalCenter
              iconText: "󰈑"; iconSize: Style.space(24)
              implicitWidth: Style.space(56); implicitHeight: Style.space(48)
              tooltipText: "Forward 10 seconds (→)"
              foreground: root.fg
              enabled: !!root.player && root.player.canSeek; opacity: enabled ? 1 : 0.4
              onClicked: root.seekBy(10)
            }
          }

          // Shuffle / repeat on the left
          Row {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(6)

            Button {
              text: "Lyrics"
              fontSize: Style.font.bodySmall
              tooltipText: "Show or hide lyrics (L)"
              foreground: root.fg
              active: root.showLyricsFs
              onClicked: root.showLyricsFs = !root.showLyricsFs
            }
            Button {
              text: "Visualizer: " + root.vizMode
              fontSize: Style.font.bodySmall
              tooltipText: "Cycle visualizer: cava / animated / off (V)"
              foreground: root.fg
              active: root.vizMode !== "off"
              onClicked: root.cycleViz()
            }
            Item { width: Style.space(8); height: 1 }
            Button {
              visible: !!root.player && root.player.shuffleSupported
              iconText: root.player && root.player.shuffle ? "󰒟" : "󰒞"; iconSize: Style.space(22)
              tooltipText: "Shuffle (S)"
              foreground: root.fg
              opacity: root.player && root.player.shuffle ? 1 : 0.5
              onClicked: root.toggleShuffle()
            }
            Button {
              visible: !!root.player && root.player.loopSupported
              iconText: !root.player || root.player.loopState === MprisLoopState.None ? "󰑗"
                : root.player.loopState === MprisLoopState.Track ? "󰑘" : "󰑖"
              iconSize: Style.space(22)
              tooltipText: "Repeat (R)"
              foreground: root.fg
              opacity: root.player && root.player.loopState !== MprisLoopState.None ? 1 : 0.5
              onClicked: root.cycleRepeat()
            }
          }

          // Volume on the right
          Row {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(10)
            visible: !!root.player && root.player.volumeSupported

            Text {
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: root.player && root.player.volume <= 0.001 ? "󰝟" : "󰕾"
              color: root.fg; font.family: root.fontFamily; font.pixelSize: Style.space(22)
              MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.toggleMute() }
            }
            PanelSlider {
              anchors.verticalCenter: parent.verticalCenter
              width: Style.space(180)
              minimum: 0; maximum: 1; step: 0.05
              value: root.player ? root.player.volume : 0
              trackColor: Qt.rgba(1, 1, 1, 0.18)
              fillColor: root.accent
              knobColor: root.accent
              onMoved: function(v) { if (root.player) root.player.volume = v }
            }
          }
        }
      }
    }
  }
}
