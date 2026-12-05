// Parser for synced (LRC) lyrics. The download itself is done by LyricsLoader.qml.

function parseLrc(text) {
  var out = []
  var rows = String(text || "").split("\n")
  for (var i = 0; i < rows.length; i++) {
    var m = rows[i].match(/^\[(\d+):(\d+(?:\.\d+)?)\](.*)$/)
    if (m) out.push({ t: parseInt(m[1]) * 60 + parseFloat(m[2]), text: m[3].trim() })
  }
  return out
}

if (typeof module !== "undefined") module.exports = { parseLrc: parseLrc }
