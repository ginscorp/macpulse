import AppKit
import SwiftUI

// Resolved only for visible rows. PID + process start protect against PID reuse.
struct IconIdentity:Hashable {let pid:Int32?,start:UInt64?}
@MainActor final class ProcessIcons {
    static let shared=ProcessIcons()
    private let cache=NSCache<NSString,NSImage>()
    private init(){cache.countLimit=128;cache.totalCostLimit=1024*1024}
    func icon(for identity:IconIdentity)->NSImage? {
        guard let pid=identity.pid,let start=identity.start,pid>0 else{return nil}
        var usage=rusage_info_v2()
        guard ARProcessUsage(pid,&usage)==0,usage.ri_proc_start_abstime==start else{return nil}
        let key="\(pid):\(start)" as NSString
        if let cached=cache.object(forKey:key){return cached}
        var source=NSRunningApplication(processIdentifier:pid)?.icon
        if source == nil {
            var path=[CChar](repeating:0,count:4096)
            if proc_pidpath(pid,&path,UInt32(path.count))>0 {
                var url=URL(fileURLWithPath:String(cString:path)).deletingLastPathComponent()
                for _ in 0..<12 {
                    if url.pathExtension.lowercased()=="app",Bundle(url:url) != nil {source=NSWorkspace.shared.icon(forFile:url.path);break}
                    let parent=url.deletingLastPathComponent();if parent==url{break};url=parent
                }
            }
        }
        guard let source,let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:32,pixelsHigh:32,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0),let graphics=NSGraphicsContext(bitmapImageRep:bitmap) else{return nil}
        NSGraphicsContext.saveGraphicsState();NSGraphicsContext.current=graphics
        source.draw(in:NSRect(x:0,y:0,width:32,height:32),from:.zero,operation:.sourceOver,fraction:1)
        NSGraphicsContext.restoreGraphicsState()
        let image=NSImage(size:NSSize(width:16,height:16));image.addRepresentation(bitmap)
        cache.setObject(image,forKey:key,cost:32*32*4);return image
    }
}
@MainActor private final class IconState:ObservableObject {@Published var image:NSImage?}
struct ProcessIcon:View {
    let pid:Int32?,start:UInt64?
    @StateObject private var state=IconState()
    var body:some View {
        Group {if let image=state.image {Image(nsImage:image).resizable().interpolation(.high)} else {Image(systemName:"terminal.fill").resizable().scaledToFit().foregroundStyle(.secondary)}}
            .frame(width:16,height:16).accessibilityHidden(true)
            .task(id:IconIdentity(pid:pid,start:start)){state.image=ProcessIcons.shared.icon(for:IconIdentity(pid:pid,start:start))}
    }
}
