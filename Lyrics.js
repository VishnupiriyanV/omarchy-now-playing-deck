// Synced lyrics from LRCLIB (https://lrclib.net). Used by the full-screen player.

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

// cb(lines) is called once with the parsed synced lines ([] when none were found).
function load(title, artist, durationSec, cb) {
  var q = "track_name=" + encodeURIComponent(title) + "&artist_name=" + encodeURIComponent(String(artist || "").split(",")[0])
  var finish = function(data) {
    cb(data && data.syncedLyrics ? parseLrc(data.syncedLyrics) : [])
  }
  fetchJson("https://lrclib.net/api/get?" + q + (durationSec ? "&duration=" + Math.round(durationSec) : ""), function(d) {
    if (d && d.syncedLyrics) { finish(d); return }
    fetchJson("https://lrclib.net/api/search?" + q, function(list) {
      var hit = null
      if (list && list.length) {
        for (var i = 0; i < list.length; i++) if (list[i].syncedLyrics) { hit = list[i]; break }
      }
      finish(hit)
    })
  })
}

if (typeof module !== "undefined") module.exports = { parseLrc: parseLrc, load: load }
