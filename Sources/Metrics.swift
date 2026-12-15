import Foundation

struct LiveCPU:Sendable {
    let total:Double?,user:Double?,system:Double?,cores:[Double?],load:[Double]
}
struct LiveMemory:Sendable {
    let total:Int64,used:Int64,wired:Int64,compressed:Int64,cached:Int64,swap:Int64?,uncompressed:Int64
    let pressure:Int?
    var percent:Double {total>0 ? Double(used)/Double(total)*100:0}
}
struct LiveInterface:Identifiable,Sendable {
    let name:String,up:Bool,download:Double?,upload:Double?
    var index:UInt32? = nil
    var volume:TransferVolume? = nil
    var id:String{name}
}
// An interface name or disk number can be recycled between two timer firings.
// The first measurement, a reset or a new identity yields a gap, never a spike.
struct TransferCounters {
    let identity: UInt64?
    let received: UInt64
    let sent: UInt64
    var fullWidth = true

    func rates(since previous: Self?, interval: Double?) -> (Double?, Double?) {
        guard let interval, let previous, identity == previous.identity, fullWidth == previous.fullWidth
        else { return (nil, nil) }
        return (LiveMath.rate(received, previous.received, interval),
                LiveMath.rate(sent, previous.sent, interval))
    }
}
struct LiveProcess:Identifiable,Sendable {
    let pid:Int32,name:String,cpu:Double?,memory:Int64,read:Double?,write:Double?,energyWatts:Double?
    var processStart:UInt64? = nil
    var id:Int32{pid}
}
struct LiveDisk:Identifiable,Sendable {
    let name:String,read:Double?,write:Double?
    var model:String? = nil
    var registryID:UInt64? = nil
    var volume:TransferVolume? = nil
    var id:String{name}
    var displayName:String { model.map{"\($0) · \(name)"} ?? name }
}
// Exact deltas within a continuous observation of one device. The values
// are transient. A reset, pause, lost sample or device change starts over.
struct TransferVolume: Equatable, Sendable {
    let incoming: UInt64
    let outgoing: UInt64

    static func next(_ previous: TransferCounters?, _ current: TransferCounters,
                     total: Self?, interval: Double?) -> Self? {
        guard let previous, let interval, interval > 0, interval <= 30,
              previous.identity == current.identity, current.fullWidth == previous.fullWidth,
              current.received >= previous.received, current.sent >= previous.sent else { return nil }
        let (a,overflowA)=(total?.incoming ?? 0).addingReportingOverflow(current.received - previous.received)
        let (b,overflowB)=(total?.outgoing ?? 0).addingReportingOverflow(current.sent - previous.sent)
        return overflowA || overflowB ? nil : Self(incoming:a,outgoing:b)
    }
}

// Passive comparison for a browser test. No timer, download, or synthetic
// samples. Baseline on the first new reading, completion at the first whole
// sample at or after 30 seconds. Use monotonic time and exact byte differences.
struct LinkMeasurement: Equatable {
    enum Phase { case idle, waiting, running, complete, interrupted }
    private(set) var phase:Phase = .idle
    private var name = ""
    private var index:UInt32?
    private var baseline:TransferVolume?
    private var start:Double = 0
    private(set) var elapsed:Double = 0
    private(set) var received:UInt64 = 0, sent:UInt64 = 0
    private(set) var peakDown:Double = 0, peakUp:Double = 0
    var active:Bool { phase == .waiting || phase == .running }
    var averageDown:Double? { elapsed > 0 ? Double(received) / elapsed : nil }
    var averageUp:Double? { elapsed > 0 ? Double(sent) / elapsed : nil }
    var adapter:String {name}
    mutating func begin(on link:LiveInterface) {
        self=Self()
        name=link.name
        index=link.index
        phase = .waiting
    }
    mutating func interrupt() {
        if active { phase = .interrupted }
    }
    mutating func observe(_ link:LiveInterface?, at uptime:Double) {
        guard active else { return }
        guard let link, link.up, link.name==name, link.index==index,
              let volume=link.volume, uptime.isFinite else { interrupt();return }
        if phase == .waiting {
            start=uptime
            baseline=volume
            phase = .running
            return
        }
        let t=uptime-start
        guard let baseline, t>elapsed, t-elapsed<=12,
              let down=link.download, let up=link.upload, down.isFinite, up.isFinite,
              volume.incoming>=baseline.incoming, volume.outgoing>=baseline.outgoing,
              volume.incoming-baseline.incoming>=received, volume.outgoing-baseline.outgoing>=sent
        else { interrupt();return }
        elapsed=t
        received=volume.incoming-baseline.incoming
        sent=volume.outgoing-baseline.outgoing
        peakDown=max(peakDown,down)
        peakUp=max(peakUp,up)
        if t>=30 {phase = .complete}
    }
}
enum DiskModelName {
    static func make(vendor:String?,product:String?)->String? {
        func clean(_ value:String?)->String? {
            guard let value else{return nil}
            let text=value.trimmingCharacters(in:.whitespacesAndNewlines)
            guard !text.isEmpty, text.count<=120, !text.unicodeScalars.contains(where:{$0.value<32}) else{return nil}
            return text
        }
        guard let product=clean(product) else{return clean(vendor)}
        guard let vendor=clean(vendor), !product.lowercased().hasPrefix(vendor.lowercased()) else{return product}
        return vendor+" "+product
    }
}
struct LiveSample:Sendable {
    let date:Date,uptime:Double,cpu:LiveCPU?,memory:LiveMemory?,interfaces:[LiveInterface],primary:String?
    let processes:[LiveProcess],disks:[LiveDisk],gpu:Double?
    var gpuAllocated:Int64? = nil,gpuInUse:Int64? = nil
    var internetInterface:String? = nil
    func network(_ selection:String = "auto") -> LiveInterface? {
        let name = selection == "auto" ? internetInterface : selection
        return interfaces.first { $0.up && $0.name == name }
    }
    var diskTotals:(read:Double?,write:Double?) {
        var read:Double?, write:Double?
        for disk in disks {
            if let value=disk.read { read=(read ?? 0)+value }
            if let value=disk.write { write=(write ?? 0)+value }
        }
        return (read,write)
    }
}
struct LivePoint:Identifiable,Sendable {
    let id:Int,segment:Int,date:Date,cpu:Double?,memory:Double?,download:Double?,upload:Double?,read:Double?,write:Double?
    let cpuUser:Double?,cpuSystem:Double?
}
enum GPUDriverStats {
    static func read(_ stats:[String:Any])->(utilization:Double?,allocated:Int64?,inUse:Int64?)? {
        func number(_ key:String)->NSNumber? {
            guard let n=stats[key] as? NSNumber,CFGetTypeID(n) != CFBooleanGetTypeID() else{return nil}
            return n
        }
        let raw=number("Device Utilization %")?.doubleValue
        let percent=raw.flatMap{$0.isFinite && (0...100).contains($0) ? $0:nil}
        func bytes(_ key:String)->Int64? {guard let n=number(key),n.int64Value>=0 else{return nil};return n.int64Value}
        let allocated=bytes("Alloc system memory"),inUse=bytes("In use system memory")
        guard percent != nil || allocated != nil || inUse != nil else{return nil}
        return(percent,allocated,inUse)
    }
}
enum HistoryWindow {
    static let maxPoints=2000
    // Samples arrive in time order. Reuse storage between updates and keep
    // hover lookup and short chart slices independent of the full history.
    static func lowerBound(_ values:[LivePoint], _ date:Date) -> Int {
        var low=0, high=values.count
        while low < high {
            let mid=(low+high)/2
            if values[mid].date < date { low=mid+1 } else { high=mid }
        }
        return low
    }
    static func append(_ point:LivePoint, to values:inout [LivePoint]) {
        if let last=values.last, point.date < last.date { values.removeAll(keepingCapacity:true) }
        values.append(point)
        let cutoff=point.date.addingTimeInterval(-3600)
        let expired=values[0].date < cutoff ? lowerBound(values,cutoff) : 0
        let count=max(expired,values.count-maxPoints)
        if count>0 { values.removeFirst(count) }
    }
    static func recent(_ values:[LivePoint], minutes:Int) -> [LivePoint] {
        guard let end=values.last?.date, minutes>0 else { return [] }
        let start=lowerBound(values,end.addingTimeInterval(-Double(minutes)*60))
        return start == 0 ? values : Array(values[start...])
    }
    static func peaks(_ values:[LivePoint]) -> (download:Double?,upload:Double?) {
        var down:Double?, up:Double?
        for p in values {
            if let value=p.download { down=max(down ?? value,value) }
            if let value=p.upload { up=max(up ?? value,value) }
        }
        return (down,up)
    }
}
enum ChartHit {
    // The horizontal axis ends at the latest displayed point, just like the graph.
    // Reject gaps rather than inventing a measurement or borrowing a distant one.
    static func nearest(_ points:[LivePoint],fraction:Double,minutes:Int)->LivePoint? {
        guard let end=points.last?.date,fraction.isFinite,(0...1).contains(fraction),minutes>0 else{return nil}
        let target=end.addingTimeInterval((fraction-1)*Double(minutes)*60)
        var index=min(HistoryWindow.lowerBound(points,target),points.count-1)
        if index>0 && abs(points[index-1].date.timeIntervalSince(target)) <= abs(points[index].date.timeIntervalSince(target)) {index-=1}
        let point=points[index]
        guard abs(point.date.timeIntervalSince(target)) <= 6 else{return nil}
        return point
    }
}
enum LiveMath {
    static func cpu(_ current:[UInt32],_ old:[UInt32])->(Double,Double,Double)? {
        guard current.count==4,old.count==4 else{return nil}
        let d=zip(current,old).map{UInt64($0 &- $1)},total=d.reduce(0,+)
        guard total>0 else{return nil}
        let user=Double(d[0]+d[3])/Double(total)*100,system=Double(d[1])/Double(total)*100
        return(user+system,user,system)
    }
    static func rate(_ value:UInt64,_ old:UInt64,_ seconds:Double)->Double? {
        guard seconds>0,seconds<=30,value>=old else{return nil}
        return Double(value-old)/seconds
    }
}
