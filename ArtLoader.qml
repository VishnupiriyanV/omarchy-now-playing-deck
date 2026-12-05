import QtQuick
import Quickshell
import Quickshell.Io

// Turns the cover-art reference a player reports over MPRIS into something safe to hand to Image.
// Every kind of reference goes through the same staging and checks, so Qt never sees a raw URL:
//   - http(s)://   downloaded by curl (8 seconds, at most 3 redirects, http/https only)
//   - file://      a regular file, copied
//   - data:image/  base64 only, decoded
//   - anything else is ignored
// The bytes are staged in a private directory created with mktemp -d (mode 0700, unpredictable
// name) under $XDG_RUNTIME_DIR, and are shown only if ALL of these hold:
//   - at most 5 MB
//   - real content type PNG, JPEG, GIF or WebP, judged by file(1) from the bytes, not the name
//   - width and height each at most 4096 and at most 16 million pixels in total
// Otherwise nothing is shown. At most one staging directory exists per `tag`; it is replaced
// when the track changes and swept on start.
Item {
  id: al

  property string url: ""
  property string tag: "popup"
  readonly property string source: _source
  property string _source: ""
  property int gen: 0
  property int runGen: 0
  property string pending: ""
  readonly property int maxBytes: 5242880
  readonly property int maxSide: 4096
  readonly property real maxPixels: 16000000

  // $1 reference, $2 tag. Prints "none", "fail", or "ok" followed by the staged file's path.
  readonly property string script: 'base="${XDG_RUNTIME_DIR:-/tmp}"\n'
    + 'rm -rf -- "$base"/now-playing-deck-art-"$2".* 2>/dev/null\n'
    + 'rm -f -- "$base"/now-playing-deck-art-"$2"-* 2>/dev/null\n'
    + '[ -n "$1" ] || { echo none; exit 0; }\n'
    + 'd=$(mktemp -d "$base/now-playing-deck-art-$2.XXXXXX") || { echo fail; exit 0; }\n'
    + 'keep=0\n'
    + 'trap \'[ "$keep" = 1 ] || rm -rf -- "$d"\' EXIT\n'
    + 'raw="$d/raw"\n'
    + 'src="$1"\n'
    + 'case "$src" in\n'
    + '  http://*|https://*)\n'
    + '    curl -sS --fail --max-time 8 --max-filesize ' + maxBytes + ' --proto =http,https --max-redirs 3 -A "now-playing-deck" -- "$src" 2>/dev/null'
    + ' | head -c ' + (maxBytes + 1) + ' > "$raw"\n'
    + '    [ "${PIPESTATUS[0]}" -eq 0 ] || { echo fail; exit 0; } ;;\n'
    + '  file://*)\n'
    + '    p="${src#file://}"; p="${p#localhost}"\n'
    + '    p="${p//\\\\/\\\\\\\\}"; p=$(printf \'%b\' "${p//%/\\\\x}")\n'
    + '    case "$p" in /*) ;; *) echo fail; exit 0 ;; esac\n'
    + '    [ -f "$p" ] || { echo fail; exit 0; }\n'
    + '    timeout 5 head -c ' + (maxBytes + 1) + ' -- "$p" > "$raw" 2>/dev/null ;;\n'
    + '  data:image/*\\;base64,*)\n'
    + '    printf \'%s\' "${src#*;base64,}" | base64 -d 2>/dev/null | head -c ' + (maxBytes + 1) + ' > "$raw" ;;\n'
    + '  *) echo fail; exit 0 ;;\n'
    + 'esac\n'
    + 'n=$(wc -c < "$raw")\n'
    + '[ "$n" -gt 0 ] && [ "$n" -le ' + maxBytes + ' ] || { echo fail; exit 0; }\n'
    + 'case "$(file --brief --mime-type -- "$raw" 2>/dev/null)" in image/png|image/jpeg|image/gif|image/webp) ;; *) echo fail; exit 0 ;; esac\n'
    + 'desc=$(file --brief -- "$raw" 2>/dev/null)\n'
    + 'if [[ "$desc" =~ ,\\ ([0-9]+)\\ ?x\\ ?([0-9]+)(,|$) ]]; then w=${BASH_REMATCH[1]}; h=${BASH_REMATCH[2]}; else echo fail; exit 0; fi\n'
    + '[ "${#w}" -le 6 ] && [ "${#h}" -le 6 ] || { echo fail; exit 0; }\n'
    + '[ "$w" -gt 0 ] && [ "$h" -gt 0 ] && [ "$w" -le ' + maxSide + ' ] && [ "$h" -le ' + maxSide + ' ] && [ $((w * h)) -le ' + maxPixels + ' ] || { echo fail; exit 0; }\n'
    + 'mv -- "$raw" "$d/cover" || { echo fail; exit 0; }\n'
    + 'keep=1\n'
    + 'echo ok\n'
    + 'echo "$d/cover"\n'

  function refresh() {
    gen++
    _source = ""
    proc.running = false
    var u = String(url || "")
    if (!/^(https?:\/\/|file:\/\/|data:image\/)/i.test(u)) u = ""
    pending = u
    runGen = gen
    attempt()
  }
  onUrlChanged: refresh()
  Component.onCompleted: refresh()   // also sweeps anything left behind by an earlier run

  function attempt() {
    if (proc.running) { retry.restart(); return }
    proc.command = ["bash", "-c", script, "stage", pending, tag]
    proc.running = true
  }
  Timer { id: retry; interval: 40; onTriggered: if (al.runGen === al.gen) al.attempt() }

  Process {
    id: proc
    stdout: StdioCollector {
      onStreamFinished: {
        if (al.runGen !== al.gen) return
        var lines = text.split("\n")
        if (lines[0] === "ok" && lines.length > 1 && lines[1] !== "") al._source = "file://" + lines[1]
      }
    }
  }
}
