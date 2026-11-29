// MPRIS TrackList helpers. busctl --json=short output is parsed here so it can be tested without the shell.

function _find(data) {
  // Returns the first array whose elements are not arrays (the flat list we want).
  if (!Array.isArray(data)) return []
  if (data.length === 0) return []
  var allFlat = true
  for (var i = 0; i < data.length; i++) if (Array.isArray(data[i])) { allFlat = false; break }
  if (allFlat) return data
  for (var j = 0; j < data.length; j++) {
    if (Array.isArray(data[j])) { var r = _find(data[j]); if (r.length || data[j].length === 0) return r }
  }
  return []
}

function parseTracks(text) {
  try {
    var obj = JSON.parse(String(text || ""))
    var list = _find(obj.data)
    var out = []
    for (var i = 0; i < list.length; i++) if (typeof list[i] === "string") out.push(list[i])
    return out
  } catch (e) { return [] }
}

function _val(m, key) {
  var v = m && m[key]
  return v && v.data !== undefined ? v.data : undefined
}

function parseMetadata(text) {
  try {
    var obj = JSON.parse(String(text || ""))
    var list = _find(obj.data)
    var out = []
    for (var i = 0; i < list.length; i++) {
      var m = list[i]
      if (!m || typeof m !== "object") continue
      var artist = _val(m, "xesam:artist")
      out.push({
        id: String(_val(m, "mpris:trackid") || ""),
        title: String(_val(m, "xesam:title") || ""),
        artist: Array.isArray(artist) ? artist.join(", ") : String(artist || "")
      })
    }
    return out
  } catch (e) { return [] }
}

if (typeof module !== "undefined") module.exports = { parseTracks: parseTracks, parseMetadata: parseMetadata }
