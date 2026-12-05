import QtQuick
import Quickshell.Io
import "Lyrics.js" as Lyrics

// Fetches synced lyrics from LRCLIB through curl with hard limits: https only, no redirects,
// 8 seconds, 256 KB. Anything oversized, failed or timed out yields "no lyrics". A new load()
// or cancel() makes any request still in flight obsolete.
Item {
  id: ld

  signal result(string key, var lines)

  readonly property int maxBytes: 262144
  property string curKey: ""
  property string query: ""
  property real duration: 0
  property int stage: 0          // 0 idle, 1 exact lookup, 2 search
  property int gen: 0
  property int runGen: 0
  property string nextUrl: ""

  readonly property string script: 'f=$(mktemp "${XDG_RUNTIME_DIR:-/tmp}/now-playing-deck.XXXXXX") || { echo fail; exit 0; }\n'
    + 'trap \'rm -f "$f"\' EXIT\n'
    + 'curl -sS --fail --max-time 8 --max-filesize ' + maxBytes + ' --proto =https --max-redirs 0'
    + ' -H "Lrclib-Client: vishnupiriyanv.now-playing-deck omarchy plugin" "$1" 2>/dev/null'
    + ' | head -c ' + (maxBytes + 1) + ' > "$f"\n'
    + 'rc=${PIPESTATUS[0]}\n'
    + 'n=$(wc -c < "$f")\n'
    + 'if [ "$n" -gt ' + maxBytes + ' ]; then echo big\n'
    + 'elif [ "$rc" -ne 0 ]; then echo fail\n'
    + 'elif [ "$n" -eq 0 ]; then echo empty\n'
    + 'else echo ok; cat "$f"; fi\n'

  function enc(s) { return encodeURIComponent(String(s || "")) }

  function cancel() {
    gen++
    stage = 0
    nextUrl = ""
    proc.running = false
  }

  function load(title, artist, dur, key) {
    cancel()
    curKey = key
    duration = dur || 0
    query = "track_name=" + enc(title) + "&artist_name=" + enc(String(artist || "").split(",")[0])
    stage = 1
    fetch("https://lrclib.net/api/get?" + query + (duration > 0 ? "&duration=" + Math.round(duration) : ""))
  }

  function fetch(url) {
    nextUrl = url
    runGen = gen
    attempt()
  }
  function attempt() {
    if (nextUrl === "") return
    if (proc.running) { retry.restart(); return }
    proc.command = ["bash", "-c", script, "fetch", nextUrl]
    nextUrl = ""
    proc.running = true
  }
  Timer { id: retry; interval: 40; onTriggered: ld.attempt() }

  function done(lines) {
    stage = 0
    result(curKey, lines)
  }

  function parseBody(raw) {
    var i = raw.indexOf("\n")
    var status = i < 0 ? raw : raw.slice(0, i)
    if (status !== "ok") return null
    try { return JSON.parse(raw.slice(i + 1)) } catch (e) { return null }
  }

  Process {
    id: proc
    stdout: StdioCollector {
      onStreamFinished: {
        if (ld.runGen !== ld.gen || ld.stage === 0) return
        var data = ld.parseBody(text)
        if (ld.stage === 1) {
          if (data && data.syncedLyrics) { ld.done(Lyrics.parseLrc(data.syncedLyrics)); return }
          ld.stage = 2
          ld.fetch("https://lrclib.net/api/search?" + ld.query)
          return
        }
        var hit = null
        if (data && data.length) {
          for (var i = 0; i < data.length; i++) if (data[i] && data[i].syncedLyrics) { hit = data[i]; break }
        }
        ld.done(hit ? Lyrics.parseLrc(hit.syncedLyrics) : [])
      }
    }
  }
}
