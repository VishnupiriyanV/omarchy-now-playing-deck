import QtQuick
import Quickshell
import Quickshell.Io

// Turns the cover-art URL a player reports over MPRIS into something safe to hand to Image.
//  - file:// and data:image/ URLs are used as they are (local, nothing is downloaded).
//  - http(s):// URLs are downloaded by curl with hard limits (8 seconds, 5 MB, at most 3
//    redirects, http/https only) into a file in $XDG_RUNTIME_DIR, which is then shown.
//  - Anything else is ignored.
// At most one cached file exists per `tag`; it is replaced when the track changes.
Item {
  id: al

  property string url: ""
  property string tag: "popup"
  readonly property string source: _source
  property string _source: ""
  property int gen: 0
  property int runGen: 0
  property string outPath: ""
  readonly property int maxBytes: 5242880

  readonly property string script: 'out="$3"\n'
    + 'rm -f "$(dirname "$out")"/now-playing-deck-art-"$2"-*\n'
    + 'curl -sS --fail --max-time 8 --max-filesize ' + maxBytes + ' --proto =http,https --max-redirs 3'
    + ' -A "now-playing-deck" "$1" 2>/dev/null | head -c ' + (maxBytes + 1) + ' > "$out.part"\n'
    + 'rc=${PIPESTATUS[0]}\n'
    + 'n=$(wc -c < "$out.part")\n'
    + 'if [ "$rc" -eq 0 ] && [ "$n" -gt 0 ] && [ "$n" -le ' + maxBytes + ' ]; then mv "$out.part" "$out" && echo ok\n'
    + 'else rm -f "$out.part"; echo fail; fi\n'

  function refresh() {
    gen++
    _source = ""
    proc.running = false
    var u = String(url || "")
    if (u === "") return
    if (/^file:\/\//i.test(u) || /^data:image\//i.test(u)) { _source = u; return }
    if (/^https?:\/\//i.test(u)) {
      var dir = Quickshell.env("XDG_RUNTIME_DIR") || "/tmp"
      outPath = dir + "/now-playing-deck-art-" + tag + "-" + gen
      runGen = gen
      attempt()
    }
  }
  onUrlChanged: refresh()
  Component.onCompleted: refresh()

  function attempt() {
    if (proc.running) { retry.restart(); return }
    proc.command = ["bash", "-c", script, "fetch", String(url), tag, outPath]
    proc.running = true
  }
  Timer { id: retry; interval: 40; onTriggered: if (al.runGen === al.gen) al.attempt() }

  Process {
    id: proc
    stdout: StdioCollector {
      onStreamFinished: {
        if (al.runGen !== al.gen) return
        if (text.trim() === "ok") al._source = "file://" + al.outPath
      }
    }
  }
}
