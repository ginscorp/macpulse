import Foundation
// Only known section identifiers are retained; future and corrupt preferences
// cannot hide the settings button or duplicate a section.
enum MenuLayout {
 static let defaults=["cpu","memory","disks","network","sensors","battery"]
 static func ordered(_ raw:String)->[String] {
  var seen=Set<String>();let picked=raw.split(separator:",").map(String.init).filter{defaults.contains($0) && seen.insert($0).inserted}
  return picked+defaults.filter{!seen.contains($0)}
 }
 static func hidden(_ raw:String)->Set<String> {Set(raw.split(separator:",").map(String.init).filter{defaults.contains($0)})}
 static func encodedHidden(_ values:Set<String>)->String {defaults.filter{values.contains($0)}.joined(separator:",")}
 static func moved(_ raw:String,section:String,offset:Int)->String {
  var arr=ordered(raw);guard let index=arr.firstIndex(of:section) else{return arr.joined(separator:",")}
  let next=index+offset;guard arr.indices.contains(next) else{return arr.joined(separator:",")};arr.swapAt(index,next);return arr.joined(separator:",")
 }
 // Only pair adjacent gauges. Dragging either away or hiding one preserves order.
 static func rows(_ order:String,hidden:String)->[[String]] {
    let excluded=Self.hidden(hidden)
    let visible=ordered(order).filter{!excluded.contains($0)}
    var rows:[[String]]=[]
    for id in visible {
        if let prior=rows.last, prior.count==1, Set([prior[0],id])==Set(["cpu","memory"]) {
            rows[rows.count-1].append(id)
        } else {rows.append([id])}
    }
    return rows
 }
}
