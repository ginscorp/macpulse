import SwiftUI
import AppKit
import ServiceManagement

private final class CopyIPAddressState:ObservableObject {
    @Published var copied=false
    private var generation=0
    func copy(_ address:String) {
        guard IPClipboard.copy(address) else {copied=false;return}
        generation+=1
        let previous=generation
        copied=true
        DispatchQueue.main.asyncAfter(deadline:.now()+2) { [weak self] in
            guard let self,self.generation==previous else{return}
            self.copied=false
        }
    }
}
private struct CopyIPAddressButton:View {
    let address:String
    @StateObject private var state=CopyIPAddressState()
    var body:some View {
        Button {state.copy(address)} label: {Image(systemName:state.copied ? "checkmark":"doc.on.doc")}
            .buttonStyle(.plain)
            .foregroundStyle(state.copied ? .green:.secondary)
            .help(state.copied ? tr("Скопировано","Copied"):tr("Скопировать IP-адрес","Copy IP address"))
            .accessibilityLabel(state.copied ? tr("Скопировано","Copied"):tr("Скопировать IP-адрес","Copy IP address"))
    }
}

struct Surface<Content:View>:View {
    @ViewBuilder var content:Content
    var body:some View{content.padding(14).frame(maxWidth:.infinity,alignment:.leading).background(Color(nsColor:.controlBackgroundColor).opacity(0.65),in:RoundedRectangle(cornerRadius:15)).overlay(RoundedRectangle(cornerRadius:15).stroke(Color.primary.opacity(0.09),lineWidth:0.7))}
}
struct MetricTile:View {
    let title:String,value:String,icon:String,color:Color
    var body:some View {
        VStack(alignment:.leading,spacing:7){
            HStack(spacing:5){Image(systemName:icon).foregroundStyle(color);Text(title).lineLimit(1).minimumScaleFactor(0.75)}.font(.system(size:10,weight:.medium)).foregroundStyle(.secondary)
            Text(value).font(.system(size:16,weight:.semibold,design:.rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
        }.frame(maxWidth:.infinity,alignment:.leading).padding(11)
            .background(Color.primary.opacity(0.035),in:RoundedRectangle(cornerRadius:10))
            .accessibilityElement(children:.combine)
    }
}
struct MetricBar:View {
    let title:String,value:String,fraction:Double?,color:Color
    var body:some View {
        VStack(spacing:5){
            HStack{Text(title).foregroundStyle(.secondary);Spacer();Text(value).monospacedDigit()}.font(.system(size:11))
            GeometryReader{g in ZStack(alignment:.leading){Capsule().fill(Color.primary.opacity(0.08));if let v=fraction,v.isFinite,v>=0{Capsule().fill(color).frame(width:g.size.width*CGFloat(min(1,v)))}}}.frame(height:5)
        }.accessibilityElement(children:.combine)
    }
}
final class ChartHoverState:ObservableObject {
    @Published var pointerX:CGFloat?
}
struct ChartHoverOverlay:View {
    let points:[LivePoint],section:MonitorSection,minutes:Int
    // Used only by the local screenshot harness. Production callers use nil.
    var previewFraction:CGFloat? = nil
    var compact=false
    @StateObject private var state=ChartHoverState()
    var body:some View {
        GeometryReader { proxy in
            let width=proxy.size.width
            let x=state.pointerX ?? previewFraction.map{$0*width}
            let point=x.flatMap{width>0 ? ChartHit.nearest(points,fraction:Double($0/width),minutes:minutes):nil}
            ZStack(alignment:.topLeading) {
                Color.clear.contentShape(Rectangle())
                if let point,let end=points.last?.date,width>0 {
                    let lineX=width*CGFloat(1+point.date.timeIntervalSince(end)/Double(minutes*60))
                    Rectangle().fill(Color.primary.opacity(0.35)).frame(width:1,height:proxy.size.height).offset(x:lineX)
                    let boxWidth:CGFloat=156
                    let left=max(0,min(width-boxWidth,lineX > width/2 ? lineX-boxWidth-5:lineX+5))
                    ChartTooltip(point:point,section:section).frame(width:boxWidth,alignment:.leading).fixedSize(horizontal:false,vertical:true).offset(x:left,y:compact && section == .cpu ? -24:0)
                }
            }.onContinuousHover{phase in
                switch phase {case .active(let location):state.pointerX=max(0,min(width,location.x));case .ended:state.pointerX=nil}
            }
        }.accessibilityLabel(tr("Наведите указатель на график, чтобы увидеть замер","Move the pointer over the chart to inspect a measurement"))
    }
}
struct ChartTooltip:View {
    let point:LivePoint,section:MonitorSection
    @Environment(\.colorScheme) private var colorScheme
    var body:some View {
        VStack(alignment:.leading,spacing:3){
            Text(point.date.formatted(date:.omitted,time:.standard)).foregroundStyle(.secondary)
            switch section {
            case .cpu:
                detail(tr("CPU всего","CPU total"),Format.percent(point.cpu),.primary)
                detail(tr("Пользователь","User"),Format.percent(point.cpuUser),.cyan)
                detail(tr("Система","System"),Format.percent(point.cpuSystem),.orange)
            case .memory:detail(tr("Память","Memory"),Format.percent(point.memory),.purple)
            case .network:detail(tr("Загрузка ↓","Download ↓"),Format.rate(point.download),.cyan);detail(tr("Отправка ↑","Upload ↑"),Format.rate(point.upload),.orange)
            case .disks:detail(tr("Чтение ↓","Read ↓"),Format.rate(point.read),.blue);detail(tr("Запись ↑","Write ↑"),Format.rate(point.write),.orange)
            default:EmptyView()
            }
        }.font(.system(size:10,weight:.medium)).monospacedDigit().padding(7)
            .background(colorScheme == .dark ? Color(red:0.13,green:0.15,blue:0.18):Color(red:0.97,green:0.97,blue:0.98),in:RoundedRectangle(cornerRadius:8))
            .overlay(RoundedRectangle(cornerRadius:8).stroke(Color.primary.opacity(0.16),lineWidth:0.7))
            .shadow(color:.black.opacity(colorScheme == .dark ? 0.25:0.12),radius:5,y:2)
            .allowsHitTesting(false)
    }
    private func detail(_ title:String,_ value:String,_ color:Color)->some View {HStack(spacing:5){Text(title).foregroundStyle(color).lineLimit(1);Spacer(minLength:2);Text(value).lineLimit(1).minimumScaleFactor(0.7)}}
}
struct MiniGraph:View {
    let points:[LivePoint],section:MonitorSection
    var minutes=10
    private func values(_ p:LivePoint)->[Double?]{switch section{case .cpu:return[p.cpu];case .memory:return[p.memory];case .network:return[p.download,p.upload];case .disks:return[p.read,p.write];default:return[]}}
    var body:some View {
        let filtered=points.filter{$0.date>=Date().addingTimeInterval(-Double(minutes*60))}
        let maxValue = [.cpu,.memory].contains(section) ? 100:max(1,filtered.flatMap{values($0).compactMap{$0}}.max() ?? 1)
        Canvas {context,size in
            for i in 0...3{let y=size.height*Double(i)/3;var p=Path();p.move(to:CGPoint(x:0,y:y));p.addLine(to:CGPoint(x:size.width,y:y));context.stroke(p,with:.color(.primary.opacity(0.07)),style:StrokeStyle(lineWidth:0.5,dash:[3,4]))}
            guard let end=filtered.last?.date else{return}
            for series in 0..<([.network,.disks].contains(section) ? 2:1) {
                var path=Path(),hasPoint=false,previousSegment:Int?
                for p in filtered {
                    guard let value=values(p)[series] else{hasPoint=false;continue}
                    let x=max(0,size.width*(1+p.date.timeIntervalSince(end)/Double(minutes*60)))
                    let y=size.height*(1-min(1,max(0,value/maxValue)))
                    if !hasPoint || previousSegment != p.segment{path.move(to:CGPoint(x:x,y:y))}else{path.addLine(to:CGPoint(x:x,y:y))}
                    hasPoint=true;previousSegment=p.segment
                }
                context.stroke(path,with:.color(series==0 ? (section == .disks ? .blue:section.color):.orange),style:StrokeStyle(lineWidth:1.7,lineJoin:.round))
            }
        }.frame(height:95).overlay{ChartHoverOverlay(points:filtered,section:section,minutes:minutes)}.accessibilityLabel(tr("График последних минут","Recent measurements chart"))
    }
}
// Independent bars leave real gaps when measurements stop or are unavailable.
struct CPUHistoryChart:View {
    let points:[LivePoint],minutes:Int
    var body:some View {
        let recent=points.filter{$0.date >= Date().addingTimeInterval(-Double(minutes*60))}
        Canvas { context,size in
            for level in 0...4 {
                let y=size.height*CGFloat(level)/4
                var line=Path();line.move(to:CGPoint(x:0,y:y));line.addLine(to:CGPoint(x:size.width,y:y))
                context.stroke(line,with:.color(.primary.opacity(0.09)),lineWidth:0.5)
            }
            guard let end=recent.last?.date else{return}
            // Do not span a missing sample or overpaint adjacent two-second samples.
            let barWidth=max(1,min(5,size.width*CGFloat(2.0/Double(minutes*60))))
            let strideCount=max(1,Int(ceil(Double(recent.count)/max(1,Double(size.width)))))
            for (index,point) in recent.enumerated() where index % strideCount == 0 || index == recent.count-1 {
                guard let user=point.cpuUser,let system=point.cpuSystem,user.isFinite,system.isFinite,user>=0,system>=0 else{continue}
                let x=size.width*CGFloat(1+point.date.timeIntervalSince(end)/Double(minutes*60))
                let u=CGFloat(min(100,user)/100)*size.height
                let s=CGFloat(min(100-min(100,user),system)/100)*size.height
                context.fill(Path(CGRect(x:x-barWidth/2,y:size.height-u,width:barWidth,height:u)),with:.color(.cyan))
                context.fill(Path(CGRect(x:x-barWidth/2,y:size.height-u-s,width:barWidth,height:s)),with:.color(.orange))
            }
        }.frame(height:92).overlay{ChartHoverOverlay(points:recent,section:.cpu,minutes:minutes)}
        .accessibilityLabel(tr("История загрузки CPU: пользователь и система", "CPU history: user and system"))
    }
}
final class PanelFields:ObservableObject {
    @Published var hovered:MonitorSection?
    @Published var minutes=10
    @Published var sensorFilter=""
    @Published var sensorTab=0
}
struct OverviewChart:View {
    let points:[LivePoint],section:MonitorSection
    var previewFraction:CGFloat? = nil
    private func value(_ p:LivePoint,_ series:Int)->Double? {
        switch section {case .cpu:return p.cpu;case .memory:return p.memory;case .network:return series==0 ? p.download:p.upload;case .disks:return series==0 ? p.read:p.write;default:return nil}
    }
    var body:some View {
        let recent=points.filter{$0.date >= Date().addingTimeInterval(-120)}
        let seriesCount = [.network,.disks].contains(section) ? 2:1
        let maximum = section == .cpu || section == .memory ? 100 : max(1,recent.flatMap{p in (0..<seriesCount).compactMap{value(p,$0)}}.max() ?? 1)
        Canvas {context,size in
            for level in 0...2 {
                let y=size.height*CGFloat(level)/2
                var line=Path();line.move(to:CGPoint(x:0,y:y));line.addLine(to:CGPoint(x:size.width,y:y))
                context.stroke(line,with:.color(.primary.opacity(0.08)),lineWidth:0.5)
            }
            guard let end=recent.last?.date else{return}
            for series in 0..<seriesCount {
                var path=Path(),connected=false,segment:Int?
                for point in recent {
                    guard let v=value(point,series),v.isFinite,v>=0 else{connected=false;continue}
                    let x=size.width * CGFloat(max(0,min(1,1+point.date.timeIntervalSince(end)/120)))
                    let y=size.height * CGFloat(1-min(1,v/maximum))
                    if !connected || segment != point.segment {path.move(to:CGPoint(x:x,y:y))} else {path.addLine(to:CGPoint(x:x,y:y))}
                    connected=true;segment=point.segment
                }
                context.stroke(path,with:.color(series==0 ? .cyan:.orange),style:StrokeStyle(lineWidth:1.5,lineCap:.round,lineJoin:.round))
            }
        }.overlay{ChartHoverOverlay(points:recent,section:section,minutes:2,previewFraction:previewFraction,compact:true)}.accessibilityLabel(tr("График за последние две минуты","Last two minutes chart"))
        .help(tr("Последние 2 минуты; пропуски означают отсутствие данных.","Last 2 minutes; gaps indicate unavailable data."))
    }
}
private struct SummaryHeights:PreferenceKey {
    static var defaultValue:[String:CGFloat]=[:]
    static func reduce(value:inout [String:CGFloat],nextValue:()->[String:CGFloat]) {value.merge(nextValue(),uniquingKeysWith:{_,new in new})}
}
private extension View {
    func summaryHeight(_ key:String)->some View {
        background(GeometryReader { proxy in Color.clear.preference(key:SummaryHeights.self,value:[key:proxy.size.height]) })
    }
}
struct SummaryView:View {
    @ObservedObject var monitor:Monitor
    var choose:(MonitorSection)->Void,settings:()->Void,close:()->Void
    var contentHeight:(CGFloat)->Void = {_ in}
    @StateObject private var fields=PanelFields()
    @AppStorage("menuOrder") private var menuOrder=""
    @AppStorage("menuHidden") private var menuHidden=""
    var body:some View {
        VStack(spacing:0){
            HStack(spacing:8){Image(systemName:"waveform.path.ecg").foregroundStyle(.cyan);Text("MacPulse").font(.system(size:14,weight:.semibold));Spacer();Circle().fill(monitor.paused ? .orange:.green).frame(width:6,height:6);Text(monitor.paused ? tr("Пауза","Paused"):tr("Сейчас","Live")).font(.system(size:10)).foregroundStyle(.secondary);Button(action:close){Image(systemName:"xmark")}.buttonStyle(.plain).help(tr("Закрыть панель","Close panel"))}.padding(.horizontal,14).padding(.vertical,10).summaryHeight("header")
            ScrollView {
                VStack(spacing:4){
                    ForEach(MenuLayout.ordered(menuOrder).filter{!MenuLayout.hidden(menuHidden).contains($0)},id:\.self){raw in
                        if let item=MonitorSection(rawValue:raw){
                            section(item){
                                switch item {
                                case .cpu:cpuOverview
                                case .memory:memoryOverview
                                case .disks:diskOverview
                                case .network:networkOverview
                                case .sensors:sensorOverview
                                case .battery:batteryOverview
                                }
                            }
                        }
                    }
                }.padding(.horizontal,9).padding(.bottom,6).summaryHeight("content")
            }
            Divider()
            HStack{Button(action:settings){Image(systemName:"gearshape")}.help(tr("Настройки","Settings"));Spacer();Text(tr("История только в памяти","History in memory only")).font(.system(size:9));Spacer();Button{monitor.paused.toggle()}label:{Image(systemName:monitor.paused ? "play.fill":"pause.fill")}.help(tr("Пауза","Pause"));Button{NSApp.terminate(nil)}label:{Image(systemName:"power")}.help(tr("Завершить MacPulse","Quit MacPulse"))}.buttonStyle(.plain).foregroundStyle(.secondary).padding(.horizontal,14).padding(.vertical,9).summaryHeight("footer")
        }.frame(width:320).frame(maxHeight:.infinity).background(.regularMaterial)
        .onPreferenceChange(SummaryHeights.self){heights in
            guard let header=heights["header"],let content=heights["content"],let footer=heights["footer"],header>0,footer>0,content>=0 else{return}
            let total=header+content+footer+1
            if total.isFinite {contentHeight(ceil(total))}
        }
    }
    private func section<Content:View>(_ section:MonitorSection,@ViewBuilder content:()->Content)->some View {
        Button{choose(section)}label:{
            VStack(alignment:.leading,spacing:5){
                HStack(spacing:6){Image(systemName:section.icon).foregroundStyle(section.color).frame(width:16);Text(section.title).font(.system(size:11,weight:.semibold));Spacer();Image(systemName:"chevron.right").font(.system(size:9,weight:.semibold)).foregroundStyle(.tertiary)}
                content()
            }.padding(.horizontal,9).padding(.vertical,7).frame(maxWidth:.infinity,alignment:.leading)
                .background(fields.hovered==section || monitor.section==section ? section.color.opacity(0.13):Color(nsColor:.controlBackgroundColor).opacity(0.46),in:RoundedRectangle(cornerRadius:10))
                .overlay(RoundedRectangle(cornerRadius:10).stroke(Color.primary.opacity(0.07),lineWidth:0.6)).contentShape(Rectangle())
        }.buttonStyle(.plain).onHover{inside in if inside {fields.hovered=section;choose(section)} else if fields.hovered==section {fields.hovered=nil}}.zIndex(fields.hovered == section ? 1:0).accessibilityLabel(section.title)
    }
    private var cpuOverview:some View {
        VStack(spacing:4){
            HStack(alignment:.center,spacing:9){
                VStack(alignment:.leading,spacing:1){Text(Format.percent(monitor.current?.cpu?.total)).font(.system(size:20,weight:.semibold,design:.rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75);Text("CPU").font(.system(size:9)).foregroundStyle(.secondary)}.frame(width:84,alignment:.leading)
                OverviewChart(points:monitor.history,section:.cpu).frame(height:33)
            }.zIndex(1)
            HStack{Text("Load "+(monitor.current?.cpu?.load.first.map{Format.number($0,2)} ?? "—"));Spacer();Text(tr("Работает ","Uptime ")+(monitor.current.map{Format.duration($0.uptime)} ?? "—"))}.font(.system(size:9)).foregroundStyle(.secondary).monospacedDigit()
        }
    }
    private var memoryOverview:some View {
        VStack(spacing:4){HStack{Text(monitor.current?.memory.map{Format.memory($0.used)} ?? "—").font(.system(size:12,weight:.semibold));Text("/ "+(monitor.current?.memory.map{Format.memory($0.total)} ?? "—")).foregroundStyle(.secondary);Spacer();Text(Format.percent(monitor.current?.memory?.percent)).monospacedDigit()}.font(.system(size:10));ProgressView(value:monitor.current?.memory?.percent ?? 0,total:100).tint(.purple).accessibilityLabel(tr("Используемая память","Memory used"))}
    }
    private func diskTotal(_ key:KeyPath<LiveDisk,Double?>)->Double? {let values=monitor.current?.disks.compactMap{$0[keyPath:key]} ?? [];return values.isEmpty ? nil:values.reduce(0,+)}
    private var diskOverview:some View {
        HStack(spacing:8){VStack(alignment:.leading,spacing:3){Text("↓ "+Format.rate(diskTotal(\.read))).foregroundStyle(.cyan);Text("↑ "+Format.rate(diskTotal(\.write))).foregroundStyle(.orange)}.font(.system(size:10,weight:.medium)).monospacedDigit().frame(width:115,alignment:.leading);OverviewChart(points:monitor.history,section:.disks).frame(height:26)}.help(tr("Чтение ↓ и запись ↑ всех доступных физических дисков.","Read ↓ and write ↑ across available physical disks."))
    }
    private var networkOverview:some View {
        VStack(alignment:.leading,spacing:4){HStack(spacing:8){VStack(alignment:.leading,spacing:3){Text("↓ "+Format.rate(monitor.selectedNetwork?.download)).foregroundStyle(.cyan);Text("↑ "+Format.rate(monitor.selectedNetwork?.upload)).foregroundStyle(.orange)}.font(.system(size:10,weight:.medium)).monospacedDigit().frame(width:115,alignment:.leading);OverviewChart(points:monitor.history,section:.network).frame(height:27)};Text(publicIPSummary).font(.system(size:9,design:.monospaced)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)}
    }
    private var sensorOverview:some View {
        VStack(spacing:3){ForEach(SensorGuide.compact(monitor.details)){s in SensorLine(reading:s,compact:true)}}
    }
    private var batteryOverview:some View {
        HStack(spacing:8){Text(Format.percent(monitor.details.battery?.percent)).font(.system(size:12,weight:.semibold)).monospacedDigit();ProgressView(value:monitor.details.battery?.percent ?? 0,total:100).tint(.green).accessibilityLabel(tr("Заряд батареи","Battery charge"));Text(batteryStatus).font(.system(size:9)).foregroundStyle(.secondary).lineLimit(1)}
    }
    private var batteryStatus:String {guard let b=monitor.details.battery else{return "—"};return b.fullCharge ? tr("Заряжена","Full"):b.charging ? tr("Заряжается","Charging"):b.external ? tr("От сети","On power"):tr("От батареи","On battery")}
    private var publicIPSummary:String {guard let address=monitor.publicAddress else{return monitor.publicAddressStatus.isEmpty ? tr("Внешний IP · ожидаем сеть…","Public IP · waiting for network…"):monitor.publicAddressStatus};return address.flag+" "+address.ip+(monitor.publicAddressStatus.isEmpty ? "":" · "+tr("кеш","cached"))}
}
struct DetailView:View {
    @ObservedObject var monitor:Monitor
    let section:MonitorSection
    var close:()->Void
    @StateObject private var fields=PanelFields()
    @StateObject private var wifiPermission=WiFiPermission()
    var body:some View {
        VStack(spacing:0){
            HStack{Image(systemName:section.icon).foregroundStyle(section.color);Text(section.title).font(.headline);Spacer();Text(monitor.paused ? tr("Пауза","Paused"):tr("Сейчас","Live")).font(.caption).foregroundStyle(.secondary);Button(action:close){Image(systemName:"xmark")}.buttonStyle(.plain)}.padding(19)
            Divider()
            ScrollView {
                LazyVStack(alignment:.leading,spacing:12){
                    panelContents
                }.padding(16)
            }
            Divider()
            HStack{Text(tr("Показатели исчезнут после выхода","Measurements clear on quit"));Spacer();Text(monitor.current?.date.formatted(date:.omitted,time:.standard) ?? "—").monospacedDigit()}.font(.system(size:10)).foregroundStyle(.secondary).padding(12)
        }.frame(width:420,height:660).background(.regularMaterial)
    }
    @ViewBuilder private var panelContents:some View {
        if section == .cpu {cpuGraph} else if [.memory,.disks,.network].contains(section){graph}
        switch section {
        case .cpu:cpu
        case .memory:memory
        case .disks:disks
        case .network:network
        case .sensors:sensors
        case .battery:battery
        }
    }
    #if MACPULSE_PREVIEW
    // ImageRenderer cannot lay out a ScrollView; render the same content unscrolled.
    var previewContents:some View {
        VStack(alignment:.leading,spacing:12){
            Label(section.title,systemImage:section.icon).font(.headline).foregroundStyle(section.color)
            panelContents
        }.padding(16).frame(width:420).background(Color(nsColor:.windowBackgroundColor))
    }
    #endif
    private var graph:some View {
        Surface {VStack(alignment:.leading,spacing:9){
            HStack(alignment:.top){
                VStack(alignment:.leading,spacing:3){
                    Text(section == .memory ? tr("ПАМЯТЬ В РАБОТЕ","MEMORY IN USE"):section == .network ? tr("СКОРОСТЬ СЕТИ","NETWORK SPEED"):tr("СКОРОСТЬ ДИСКОВ","DISK THROUGHPUT")).font(.system(size:9,weight:.semibold)).foregroundStyle(.secondary)
                    if section == .memory {Text(graphValue).font(.system(size:27,weight:.semibold,design:.rounded)).monospacedDigit()}
                    else {HStack(spacing:14){Text("↓ "+graphValue).foregroundStyle(section == .disks ? .blue:.cyan);Text("↑ "+graphSecondValue).foregroundStyle(.orange)}.font(.system(size:14,weight:.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)}
                }
                Spacer(minLength:4);intervalPicker
            }
            MiniGraph(points:monitor.history,section:section,minutes:fields.minutes)
            HStack{Text("−\(fields.minutes) "+tr("мин","min"));Spacer();Text(tr("Сейчас","Now"))}.font(.system(size:9)).foregroundStyle(.secondary)
            if [.network,.disks].contains(section){HStack(spacing:14){Label(section == .network ? tr("Загрузка","Download"):tr("Чтение","Read"),systemImage:"circle.fill").foregroundStyle(section == .disks ? .blue:section.color);Label(section == .network ? tr("Отправка","Upload"):tr("Запись","Write"),systemImage:"circle.fill").foregroundStyle(.orange)}.font(.system(size:10))}
        }}
    }
    private func diskRate(_ key:KeyPath<LiveDisk,Double?>)->Double?{let a=monitor.current?.disks.compactMap{$0[keyPath:key]} ?? [];return a.isEmpty ? nil:a.reduce(0,+)}
    private var graphValue:String{switch section{case .cpu:return Format.percent(monitor.current?.cpu?.total);case .memory:return Format.percent(monitor.current?.memory?.percent);case .network:return Format.rate(monitor.selectedNetwork?.download);default:return Format.rate(diskRate(\.read))}}
    private var graphSecondValue:String{section == .network ? Format.rate(monitor.selectedNetwork?.upload):Format.rate(diskRate(\.write))}
    @ViewBuilder private var intervalPicker:some View {
        #if MACPULSE_PREVIEW
        HStack(spacing:0){Text(tr("2 мин","2 min")).frame(maxWidth:.infinity);Text(tr("10 мин","10 min")).frame(maxWidth:.infinity).padding(.vertical,4).background(Color.accentColor,in:RoundedRectangle(cornerRadius:5)).foregroundStyle(.white);Text(tr("1 ч","1 hr")).frame(maxWidth:.infinity)}.font(.system(size:10)).frame(width:180).background(Color.primary.opacity(0.08),in:RoundedRectangle(cornerRadius:6))
        #else
        Picker("",selection:$fields.minutes){Text(tr("2 мин","2 min")).tag(2);Text(tr("10 мин","10 min")).tag(10);Text(tr("1 ч","1 hr")).tag(60)}.labelsHidden().pickerStyle(.segmented).frame(width:180)
        #endif
    }
    private var cpuGraph:some View {
        Surface{VStack(alignment:.leading,spacing:8){
            HStack(alignment:.center){
                VStack(alignment:.leading,spacing:2){Text(tr("ОБЩАЯ ЗАГРУЗКА", "TOTAL USAGE")).font(.system(size:9,weight:.semibold)).foregroundStyle(.secondary);Text(Format.percent(monitor.current?.cpu?.total)).font(.system(size:27,weight:.semibold,design:.rounded)).monospacedDigit()}
                Spacer();intervalPicker
            }
            CPUHistoryChart(points:monitor.history,minutes:fields.minutes)
            HStack{Text("−\(fields.minutes) "+tr("мин","min"));Spacer();Text(tr("Сейчас","Now"))}.font(.system(size:9)).foregroundStyle(.secondary)
            HStack(spacing:14){Label(tr("Пользователь","User"),systemImage:"circle.fill").foregroundStyle(.cyan);Label(tr("Система","System"),systemImage:"circle.fill").foregroundStyle(.orange);Spacer()}.font(.system(size:10))
        }}
    }
    private var cpu:some View {
        VStack(spacing:12){
            Surface{VStack(alignment:.leading,spacing:9){
                row(tr("Частота · экономичные ядра","Frequency · efficiency cores"),monitor.details.cpuFrequency?.efficiencyMHz.map{Format.number($0/1000,2)+" GHz"} ?? "—")
                row(tr("Частота · производительные ядра","Frequency · performance cores"),monitor.details.cpuFrequency?.performanceMHz.map{Format.number($0/1000,2)+" GHz"} ?? "—")
                row(tr("Частота GPU · оценка","GPU frequency · estimate"),monitor.details.cpuFrequency?.gpuMHz.map{Format.number($0/1000,2)+" GHz"} ?? "—")
                Text(tr("Средняя частота при активности за интервал; GPU — экспериментальная оценка. Доступность зависит от модели Mac.","Mean frequency while active over the interval; GPU is an experimental estimate. Availability depends on Mac model.")).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }}
            Surface{VStack(alignment:.leading,spacing:9){row(tr("Пользователь / система","User / system"),Format.percent(monitor.current?.cpu?.user)+" / "+Format.percent(monitor.current?.cpu?.system));row("GPU",Format.percent(monitor.current?.gpu));row(tr("GPU · используется системной памяти","GPU · system memory in use"),monitor.current?.gpuInUse.map(Format.memory) ?? "—");row(tr("GPU · выделено системной памяти","GPU · system memory allocated"),monitor.current?.gpuAllocated.map(Format.memory) ?? "—");Text(tr("Показания драйвера GPU: на Apple Silicon память общая, это не объём отдельной видеопамяти.","GPU driver counters: Apple silicon uses unified memory; these are not dedicated VRAM capacity.")).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true);row("Load · 1 / 5 / 15",monitor.current?.cpu?.load.map{Format.number($0,2)}.joined(separator:" / ") ?? "—");row(tr("С последнего включения","Uptime"),monitor.current.map{Format.duration($0.uptime)} ?? "—")}}
            Surface{VStack(alignment:.leading,spacing:11){
                Text(tr("Логические процессоры","Logical processors")).font(.system(size:12,weight:.semibold))
                LazyVGrid(columns:[GridItem(.adaptive(minimum:62))],spacing:12){ForEach(Array((monitor.current?.cpu?.cores ?? []).enumerated()),id:\.offset){i,value in
                    VStack(spacing:4){
                        ZStack {Circle().stroke(Color.primary.opacity(0.08),lineWidth:4);Circle().trim(from:0,to:CGFloat(min(1,max(0,(value ?? 0)/100)))).stroke(.cyan,style:StrokeStyle(lineWidth:4,lineCap:.round)).rotationEffect(.degrees(-90));Text("\(i+1)").font(.system(size:10,weight:.medium)).foregroundStyle(.secondary)}.frame(width:34,height:34)
                        Text(Format.percent(value)).font(.system(size:10,weight:.medium)).monospacedDigit()
                    }.frame(maxWidth:.infinity).accessibilityLabel(tr("Логический процессор ","Logical processor ")+"\(i+1): "+Format.percent(value))
                }}
            }}
            cpuProcesses
        }
    }
    private var cpuProcesses:some View {
        let list=(monitor.current?.processes ?? []).sorted{($0.cpu ?? -1)>($1.cpu ?? -1)}
        return Surface{VStack(alignment:.leading,spacing:9){
            HStack{Text(tr("Процессы","Processes")).font(.system(size:12,weight:.semibold));Spacer();Text("CPU").font(.system(size:10)).foregroundStyle(.secondary)}
            if list.isEmpty {Text(tr("Ожидаем данные процессов…","Waiting for process data…")).font(.caption).foregroundStyle(.secondary)}
            ForEach(list.prefix(12)){p in
                VStack(spacing:4){HStack{ProcessIcon(pid:p.pid,start:p.processStart);Text(p.name).lineLimit(1).truncationMode(.middle);Spacer(minLength:10);Text(Format.percent(p.cpu)).monospacedDigit()}.font(.system(size:11));GeometryReader{g in ZStack(alignment:.leading){Capsule().fill(Color.primary.opacity(0.06));if let v=p.cpu,v.isFinite,v>=0 {Capsule().fill(Color.cyan.opacity(0.7)).frame(width:g.size.width*CGFloat(min(1,v/100)))}}}.frame(height:3)}
            }
            Text(tr("100% процесса соответствует одному логическому процессору; при работе на нескольких значение может быть выше.","100% process CPU equals one logical processor; a multicore process can exceed 100%.")).font(.caption2).foregroundStyle(.secondary)
        }}
    }
    private var memory:some View {
        VStack(spacing:12){
            if let m=monitor.current?.memory {
                HStack(spacing:8){MetricTile(title:tr("Используется","In use"),value:Format.memory(m.used),icon:"memorychip",color:.purple);MetricTile(title:tr("Всего RAM","Physical memory"),value:Format.memory(m.total),icon:"square.stack.3d.up",color:.purple)}
                Surface{VStack(alignment:.leading,spacing:12){
                    Text(tr("Состав и давление","Memory details & pressure")).font(.system(size:12,weight:.semibold))
                    MetricBar(title:tr("Используется","In use"),value:Format.memory(m.used)+" / "+Format.memory(m.total),fraction:m.total>0 ? Double(m.used)/Double(m.total):nil,color:.purple)
                    row(tr("Давление памяти","Memory pressure"),Format.pressure(m.pressure))
                    row(tr("Сжато в памяти","Compressed footprint"),Format.memory(m.compressed))
                    row(tr("До сжатия","Before compression"),Format.memory(m.uncompressed))
                    row(tr("Степень сжатия","Compression ratio"),m.compressed>0 ? Format.number(Double(m.uncompressed)/Double(m.compressed))+"×":"—")
                    row(tr("Закреплено системой","Wired"),Format.memory(m.wired))
                    row(tr("Кеш файлов","Cached files"),Format.memory(m.cached))
                    row("Swap",m.swap.map(Format.memory) ?? "—")
                }}
            } else {Surface{Text(tr("Ожидаем данные памяти…","Waiting for memory data…")).font(.caption).foregroundStyle(.secondary)}}
            processList(.memory)
        }
    }
    private var disks:some View {
        VStack(spacing:12){
            if monitor.details.volumes.isEmpty {Surface{Text(tr("Диски пока не обнаружены","No volumes available yet")).font(.caption).foregroundStyle(.secondary)}}
            ForEach(monitor.details.volumes){v in Surface{VStack(alignment:.leading,spacing:10){
                HStack(spacing:9){Image(systemName:v.internalDisk ? "internaldrive.fill":"externaldrive.fill").font(.system(size:18)).foregroundStyle(.orange).frame(width:32,height:32).background(Color.orange.opacity(0.12),in:RoundedRectangle(cornerRadius:8));VStack(alignment:.leading,spacing:2){Text(v.name).font(.system(size:12,weight:.semibold)).lineLimit(1);Text(v.internalDisk ? tr("Внутренний том","Internal volume"):tr("Внешний том","External volume")).font(.system(size:10)).foregroundStyle(.secondary)};Spacer();Text(Format.size(v.free)).font(.system(size:14,weight:.semibold,design:.rounded)).monospacedDigit()}
                MetricBar(title:tr("Занято / всего","Used / total"),value:Format.size(max(0,v.total-v.free))+" / "+Format.size(v.total),fraction:v.total>0 ? Double(max(0,v.total-v.free))/Double(v.total):nil,color:.orange)
            }}}
            Surface{VStack(alignment:.leading,spacing:10){Text(tr("Физические диски · скорость","Physical disks · throughput")).font(.system(size:12,weight:.semibold));if (monitor.current?.disks ?? []).isEmpty{Text(tr("Скорость недоступна","Throughput unavailable")).font(.caption).foregroundStyle(.secondary)};ForEach(monitor.current?.disks ?? []){d in row((monitor.diskVolumeNames[d.name] ?? []).joined(separator:", ").isEmpty ? d.name : (monitor.diskVolumeNames[d.name] ?? []).joined(separator:", ")+" · "+d.name,"↓ "+Format.rate(d.read)+"   ↑ "+Format.rate(d.write))};Text(tr("Чтение ↓ · запись ↑. Общие APFS-тома используют одно свободное пространство.","Read ↓ · write ↑. APFS volumes share container free space.")).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)}}
            let smart=monitor.details.smart.filter{$0.key.hasSuffix("PercentageUsed") || $0.key.hasSuffix("TemperatureC") || $0.key.hasSuffix("CriticalWarning")}
            if !smart.isEmpty {Surface{VStack(alignment:.leading,spacing:9){Text("SMART").font(.system(size:12,weight:.semibold));ForEach(smart,id:\.key){f in row(smartTitle(f),smartValue(f))}}}}
            Text(tr("SMART доступен только если его передает накопитель и USB-мост. Отсутствие данных не означает исправность.","SMART availability depends on the drive and USB bridge. Missing data does not mean healthy.")).font(.caption2).foregroundStyle(.secondary)
            processList(.disks)
        }
    }
    private func smartTitle(_ f:HardwareField)->String {
        let disk=f.key.split(separator:".").dropFirst().first.map(String.init) ?? "SSD"
        let label=f.key.hasSuffix("PercentageUsed") ? tr("Износ SSD","SSD endurance used"):f.key.hasSuffix("TemperatureC") ? tr("Температура SSD","SSD temperature"):tr("Состояние SMART","SMART status")
        return label+" · "+disk
    }
    private func smartValue(_ f:HardwareField)->String{if f.key.hasSuffix("PercentageUsed"){return f.value+tr("% ресурса использовано","% endurance used")};if f.key.hasSuffix("TemperatureC"){return Format.number(Double(f.value))+" °C"};return f.value=="0" ? tr("Нет предупреждений","No critical warnings"):f.value}
    private var internetInterfaceLabel: String {
        let title = tr("Основное подключение", "Main connection")
        return monitor.current?.internetInterface.map { title + " · " + $0 } ?? title
    }
    private var network:some View {
        VStack(spacing:12){
            HStack(spacing:8){MetricTile(title:tr("Загрузка","Download"),value:Format.rate(monitor.selectedNetwork?.download),icon:"arrow.down",color:.cyan);MetricTile(title:tr("Отправка","Upload"),value:Format.rate(monitor.selectedNetwork?.upload),icon:"arrow.up",color:.orange)}
            Surface{VStack(alignment:.leading,spacing:9){
                HStack{Text(tr("Внешний IP","Public IP")).font(.caption.bold());Spacer();Button{monitor.refreshPublicAddress()}label:{Image(systemName:"arrow.clockwise")}.buttonStyle(.plain).disabled(monitor.publicAddressLoading).help(tr("Обновить внешний IP","Refresh public IP"))}
                if let address=monitor.publicAddress {
                    HStack{Text(address.flag+" "+address.ip).font(.system(size:16,weight:.medium,design:.monospaced)).textSelection(.enabled);Spacer();CopyIPAddressButton(address:address.ip)}
                    Text(tr("Проверен ","Checked ")+address.checked.formatted(date:.omitted,time:.shortened)).font(.caption2).foregroundStyle(.secondary)
                }
                if !monitor.publicAddressStatus.isEmpty{Text(monitor.publicAddressStatus).font(.caption).foregroundStyle(.secondary)}
                Text(tr("Страна выхода в интернет, в том числе через VPN; это не твоя геопозиция. Кеш 15 минут. Проверка через ipwho.is только при открытом меню.","Country of the internet exit, including VPN; not your location. Cached for 15 minutes. Lookup via ipwho.is only while the menu is open.")).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }}
            Surface{VStack(alignment:.leading,spacing:10){Picker(tr("Интерфейс","Interface"),selection:$monitor.interface){Text(internetInterfaceLabel).tag("auto");ForEach(monitor.current?.interfaces.filter(\.up) ?? []){i in Text(i.name).tag(i.name)}};row(tr("Загрузка","Download"),Format.rate(monitor.selectedNetwork?.download));row(tr("Отправка","Upload"),Format.rate(monitor.selectedNetwork?.upload));if let name=monitor.selectedNetwork?.name{ForEach(monitor.details.addresses[name] ?? [],id:\.self){ip in HStack(spacing:8){row(ip.contains(":") ? "IPv6":"IPv4",ip);CopyIPAddressButton(address:ip)}}};Text(tr("Локальные адреса выбранного интерфейса. Внешний IP выше относится к маршруту запроса; VPN с раздельной маршрутизацией может использовать другие адреса для других приложений.","Local addresses of the selected interface. Public IP above belongs to the lookup route; split-tunnel VPN may use different exits for other applications.")).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)}}
            if let wifi=monitor.details.wifi {Surface{VStack(alignment:.leading,spacing:9){
                Label("Wi‑Fi · "+wifi.interface,systemImage:"wifi").font(.system(size:12,weight:.semibold)).foregroundStyle(.cyan)
                row(tr("Имя сети","Network name"),wifi.ssid ?? "—")
                row("BSSID",wifi.bssid ?? "—")
                row(tr("Канал / диапазон","Channel / band"),(wifi.channel.map{String($0)} ?? "—")+" / "+(wifi.band ?? "—"))
                row(tr("Ширина канала","Channel width"),wifi.widthMHz.map{"\($0) MHz"} ?? "—")
                row(tr("Сигнал / шум","Signal / noise"),(wifi.rssi.map{"\($0) dBm"} ?? "—")+" / "+(wifi.noise.map{"\($0) dBm"} ?? "—"))
                row(tr("Скорость соединения Wi‑Fi","Wi‑Fi link rate"),wifi.transmitMbps.map{Format.number($0)+" Mbps"} ?? "—")
                Text(tr("Скорость Wi‑Fi не равна скорости интернета. Имя сети и BSSID могут требовать разрешения геолокации macOS. MacPulse не запрашивает координаты и не сохраняет их.","Wi-Fi link rate is not internet throughput. SSID and BSSID may require macOS location permission. MacPulse does not request or save coordinates.")).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                if wifi.ssid == nil || wifi.bssid == nil {
                    Button(tr("Разрешить имя сети и BSSID…","Allow Wi-Fi name and BSSID…")){wifiPermission.request()}.disabled(wifiPermission.state == .requesting)
                    if wifiPermission.state == .denied {Text(tr("Доступ запрещён. Измени его в настройках macOS: Конфиденциальность и безопасность → Службы геолокации.","Access denied. Change it in macOS System Settings: Privacy & Security → Location Services.")).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)}
                    if wifiPermission.state == .authorized {Text(tr("Разрешение получено. Данные появятся при следующем обновлении, если macOS их отдаст.","Permission granted. Values appear on refresh if macOS provides them.")).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)}
                }
            }}}
            Surface{VStack(alignment:.leading,spacing:10){HStack{Text(tr("Приложения в сети","Network applications")).font(.system(size:12,weight:.semibold));Spacer();Text("↓ / ↑").font(.system(size:10)).foregroundStyle(.secondary)};ForEach(monitor.network.prefix(12)){p in VStack(alignment:.leading,spacing:3){HStack{ProcessIcon(pid:p.pid,start:p.processStart);Text(p.name).font(.system(size:11,weight:.medium)).lineLimit(1);Spacer(minLength:8);Text("↓ "+Format.rate(p.download)).foregroundStyle(.cyan);Text("↑ "+Format.rate(p.upload)).foregroundStyle(.orange)}.font(.system(size:10)).monospacedDigit()};Divider()};if monitor.network.isEmpty{Text(monitor.networkStatus.isEmpty ? tr("Измеряем скорость…","Measuring rates…"):monitor.networkStatus).font(.caption).foregroundStyle(.secondary)};Text(tr("Обновление раз в 5 секунд. Все внешние интерфейсы. Здесь отдельные процессы, включая помощники приложений. Значения могут отличаться от общего графика.","Updated every 5 seconds. All external interfaces. Entries are processes, including app helpers. Rates may differ from the interface chart.")).font(.caption2).foregroundStyle(.secondary)}}
        }
    }
    private var sensors:some View {
        VStack(alignment:.leading,spacing:12){
            sensorTabs
            if fields.sensorTab==0 {
                Surface{VStack(alignment:.leading,spacing:10){
                    HStack{Label(tr("Основные показатели","Key readings"),systemImage:"thermometer.medium").font(.system(size:12,weight:.semibold));Spacer();Text(tr("В реальном времени","Live")).font(.system(size:9)).foregroundStyle(.secondary)}
                    ForEach(SensorGuide.compact(monitor.details)){s in SensorLine(reading:s)}
                }}
                let extra=SensorGuide.readings(monitor.details).filter{!["ane","battery","cpu-e","cpu-p"].contains($0.id) && $0.unit != "rpm"}
                if !extra.isEmpty{Surface{VStack(alignment:.leading,spacing:10){Text(tr("Другие температуры","More temperatures")).font(.system(size:12,weight:.semibold));ForEach(extra){s in SensorLine(reading:s)}}}}
                Text(tr("Наведись на показатель, чтобы узнать источник. Группы CPU, ANE, SoC и питания показывают среднее доступных датчиков. Полоски — шкала, а не оценка исправности. Управление вентилятором не меняется.","Hover a reading to see its source. CPU, ANE, SoC and power groups show the average of available probes. Bars show a scale, not a health verdict. Fan control is not changed.")).font(.caption2).foregroundStyle(.secondary)
            } else {
                TextField(tr("Название, код или назначение","Name, code or purpose"),text:$fields.sensorFilter).textFieldStyle(.roundedBorder)
                if fields.sensorTab==2 {
                    Text(tr("Как составлена сводка","How the overview is calculated")).font(.subheadline.bold())
                    ForEach(SensorGuide.readings(monitor.details).filter{matches($0.title+" "+$0.sources.joined(separator:" ")+" "+$0.explanation)}){s in
                        Surface{VStack(alignment:.leading,spacing:6){Text(s.title).font(.caption.bold());Text(s.explanation).font(.caption);Text(s.sources.isEmpty ? tr("Источник пока недоступен","Source currently unavailable"):s.sources.joined(separator:" · ")).font(.system(size:9,design:.monospaced)).foregroundStyle(.secondary).textSelection(.enabled)}}
                    }
                    Text(tr("Аппаратные датчики","Hardware probes")).font(.subheadline.bold())
                }
                Text(tr("Известные назначения сверены с именами Apple HID и справочником Stats (MIT). Неизвестные коды отмечены явно. Нумерация датчиков не означает нумерацию ядер.","Known mappings follow Apple HID names and the Stats reference (MIT). Unknown codes are identified explicitly. Probe indices do not identify CPU cores.")).font(.caption2).foregroundStyle(.secondary)
                ForEach(["°C","rpm","W","V","A"],id:\.self){unit in
                    let list=monitor.details.sensors.filter{$0.unit==unit && matches($0.name+" "+$0.id+" "+SensorGuide.description($0))}
                    if !list.isEmpty {
                        Surface {
                            LazyVStack(alignment:.leading,spacing:10){
                                Text(unitTitle(unit)).font(.caption.bold()).foregroundStyle(.cyan)
                                ForEach(list){s in rawSensor(s)}
                            }
                        }
                    }
                }
                if !fields.sensorFilter.isEmpty && !monitor.details.sensors.contains(where:{matches($0.name+" "+$0.id+" "+SensorGuide.description($0))}){Text(tr("Аппаратных совпадений нет","No hardware matches")).font(.caption).foregroundStyle(.secondary)}
            }
        }
    }
    @ViewBuilder private var sensorTabs:some View {
        #if MACPULSE_PREVIEW
        HStack(spacing:0){Text(tr("Главное","Overview")).frame(maxWidth:.infinity).padding(.vertical,5).background(Color.accentColor,in:RoundedRectangle(cornerRadius:5)).foregroundStyle(.white);Text(tr("Все датчики","All sensors")).frame(maxWidth:.infinity);Text(tr("Справочник","Guide")).frame(maxWidth:.infinity)}.font(.system(size:10)).background(Color.primary.opacity(0.08),in:RoundedRectangle(cornerRadius:6))
        #else
        Picker("",selection:$fields.sensorTab){Text(tr("Главное","Overview")).tag(0);Text(tr("Все датчики","All sensors")).tag(1);Text(tr("Справочник","Guide")).tag(2)}.labelsHidden().pickerStyle(.segmented).onChange(of:fields.sensorTab){monitor.setFullSensors(fields.sensorTab != 0)}
        #endif
    }
    private func rawSensor(_ s:Sensor)->some View {
        VStack(alignment:.leading,spacing:4){
            HStack{
                VStack(alignment:.leading,spacing:2){Text(s.name).font(.caption);Text(s.id).font(.system(size:9,design:.monospaced)).foregroundStyle(.secondary)}
                Spacer();Text(Format.number(s.value)+" "+s.unit).font(.caption).monospacedDigit()
            }.help(SensorGuide.description(s))
            if fields.sensorTab==2{Text(SensorGuide.description(s)).font(.caption2).foregroundStyle(.secondary)}
        }
    }
    private func matches(_ value:String)->Bool{fields.sensorFilter.isEmpty || value.localizedCaseInsensitiveContains(fields.sensorFilter)}
    private func unitTitle(_ unit:String)->String{switch unit{case "°C":return tr("Температура","Temperature");case "rpm":return tr("Вентиляторы · только чтение","Fans · read only");case "W":return tr("Мощность","Power");case "V":return tr("Напряжение","Voltage");default:return tr("Ток","Current")}}
    private var battery:some View {
        VStack(spacing:12){if let b=monitor.details.battery{
            Surface{VStack(alignment:.leading,spacing:12){
                HStack(alignment:.center){VStack(alignment:.leading,spacing:3){Text(tr("ЗАРЯД БАТАРЕИ","BATTERY CHARGE")).font(.system(size:9,weight:.semibold)).foregroundStyle(.secondary);Text(Format.percent(b.percent)).font(.system(size:32,weight:.semibold,design:.rounded)).monospacedDigit()};Spacer();Image(systemName:b.charging ? "battery.100percent.bolt":"battery.100percent").font(.system(size:27)).foregroundStyle(.green)}
                MetricBar(title:b.fullCharge ? tr("Полностью заряжена","Fully charged"):b.charging ? tr("Заряжается","Charging"):b.external ? tr("Питание от адаптера","On power adapter"):tr("Питание от батареи","On battery"),value:b.minutes.map{Format.duration($0*60)} ?? "—",fraction:b.percent.map{$0/100},color:.green)
                Text(b.fullCharge ? tr("Батарея полностью заряжена","Battery is fully charged"):b.external && !b.charging ? tr("Подключен адаптер питания","Power adapter connected"):b.charging ? tr("Оценка времени до полной зарядки","Estimated time until full"):tr("Оценка оставшегося времени macOS","macOS estimated time remaining")).font(.system(size:10)).foregroundStyle(.secondary)
            }}
            if let session = monitor.batterySession {
                let durations = session.durations(at: .now())
                Surface {
                    VStack(alignment: .leading, spacing: 10) {
                        row(tr("На батарее всего", "Total on battery"), Format.duration(durations.total))
                            .help(tr("Включая время сна Mac", "Includes time Mac spent asleep"))
                        row(tr("Работа без сна", "Awake on battery"), Format.duration(durations.awake))
                            .help(tr("Время, пока Mac не спал", "Time Mac was awake"))
                        if session.partial {
                            Text(tr("С начала наблюдения", "Since tracking began"))
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            HStack(spacing:8){MetricTile(title:tr("Состояние","Health"),value:Format.percent(b.health),icon:"heart.fill",color:.green);MetricTile(title:tr("Циклы","Cycles"),value:Format.number(b.cycles,0),icon:"arrow.triangle.2.circlepath",color:.green);MetricTile(title:tr("Температура","Temperature"),value:b.temperature.map{Format.number($0)+" °C"} ?? "—",icon:"thermometer.medium",color:.orange)}
            Surface{VStack(alignment:.leading,spacing:10){Text(tr("Подробнее о батарее","Battery details")).font(.system(size:12,weight:.semibold));row(tr("Здоровье · от заводской емкости","Health · relative to design"),Format.percent(b.health));row(tr("Емкость / заводская","Full / design capacity"),Format.number(b.full,0)+" / "+Format.number(b.design,0)+" mAh");row(tr("Мощность батареи","Battery power"),b.watts.map{Format.number($0)+" W"} ?? "—");row(tr("Состояние macOS","macOS condition"),b.condition=="Good" ? tr("Нормальное","Normal"):b.condition)}}
            Text(tr("Оставшееся время — оценка macOS, может быть недоступно. Емкость — показание контроллера. Мощность со знаком: заряд / разряд.","Time remaining is a macOS estimate and may be unavailable. Capacity comes from the controller. Signed battery power: charge / discharge.")).font(.caption2).foregroundStyle(.secondary)
            processList(.battery)
        }else{Surface{Text(tr("Встроенная батарея не обнаружена","No internal battery found")).font(.caption).foregroundStyle(.secondary)}}}
    }
    private func processList(_ mode:MonitorSection)->some View {
        let all=monitor.current?.processes ?? []
        let energyAvailable=mode == .battery && all.contains{$0.energyWatts != nil}
        func score(_ p:LiveProcess)->Double? {
            if energyAvailable{return p.energyWatts}
            if mode == .memory{return Double(p.memory)}
            if mode == .disks{let values=[p.read,p.write].compactMap{$0};return values.isEmpty ? nil:values.reduce(0,+)}
            return p.cpu
        }
        let list=all.sorted{(score($0) ?? -1)>(score($1) ?? -1)}
        let peak=max(1,list.compactMap{score($0)}.filter{$0.isFinite && $0>=0}.max() ?? 1)
        let tint:Color=mode == .memory ? .purple:mode == .disks ? .orange:.green
        return Surface{VStack(alignment:.leading,spacing:10){
            HStack{Text(energyAvailable ? tr("Энергия процессов · CPU","Process energy · CPU"):mode == .battery ? tr("Нагрузка приложений · CPU","Application activity · CPU"):tr("Процессы","Processes")).font(.system(size:12,weight:.semibold));Spacer();Text(mode == .memory ? tr("Память","Memory"):mode == .disks ? "↓ / ↑":energyAvailable ? "W":"CPU").font(.system(size:10)).foregroundStyle(.secondary)}
            if list.isEmpty{Text(tr("Ожидаем данные процессов…","Waiting for process data…")).font(.caption).foregroundStyle(.secondary)}
            ForEach(list.prefix(12)){p in
                VStack(spacing:4){
                    HStack{ProcessIcon(pid:p.pid,start:p.processStart);Text(p.name).lineLimit(1).truncationMode(.middle);Spacer(minLength:8);Text(energyAvailable ? p.energyWatts.map{Format.number($0,3)+" W"} ?? "—":mode == .memory ? Format.memory(p.memory):mode == .disks ? "↓ "+Format.rate(p.read)+"  ↑ "+Format.rate(p.write):Format.percent(p.cpu)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)}.font(.system(size:11))
                    GeometryReader{g in ZStack(alignment:.leading){Capsule().fill(Color.primary.opacity(0.06));if let v=score(p),v.isFinite,v>=0{Capsule().fill(tint.opacity(0.7)).frame(width:g.size.width*CGFloat(min(1,v/peak)))}}}.frame(height:3)
                }
            }
            Text(energyAvailable ? tr("Оценка macOS для CPU процесса. Не включает весь расход GPU, экрана и сети; это не доля общего разряда батареи.","macOS estimate for process CPU energy. It excludes total GPU, display and network power; it is not a share of battery drain."):mode == .battery ? tr("CPU помогает найти активные приложения, но не измеряет их расход батареи. Отдельная оценка энергии пока недоступна.","CPU identifies active apps; it does not measure their battery use. Per-app energy estimate is not available yet."):tr("Доступные процессы, включая помощники приложений. Длина полосы относительно самого активного процесса.","Available processes, including app helpers. Bars are relative to the most active process.")).font(.caption2).foregroundStyle(.secondary)
        }}
    }
    private func row(_ title:String,_ value:String)->some View {HStack(alignment:.firstTextBaseline,spacing:12){Text(title).foregroundStyle(.secondary).lineLimit(2);Spacer(minLength:8);Text(value).multilineTextAlignment(.trailing).monospacedDigit().textSelection(.enabled)}.font(.system(size:11))}
}

struct SettingsView:View {
    var changed:()->Void,close:()->Void
    @AppStorage("language") private var language="ru"
    @AppStorage("theme") private var theme="system"
    @AppStorage("publicIP") private var publicIP=true
    @AppStorage("menuOrder") private var menuOrder=""
    @AppStorage("menuHidden") private var menuHidden=""
    @StateObject private var login=LoginItemController()
    var body:some View {
        ScrollView {VStack(alignment:.leading,spacing:20){HStack{Text("MacPulse").font(.title2.bold());Spacer();Button(action:close){Image(systemName:"xmark")}.buttonStyle(.plain)}
            Surface{VStack(alignment:.leading,spacing:8){
                Toggle(tr("Запускать при входе в macOS","Launch at login"),isOn:Binding(get:{login.requested},set:{login.setEnabled($0)}))
                Text(loginStateText).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                if login.state == .requiresApproval {Button(tr("Открыть настройки входа","Open Login Items settings")){SMAppService.openSystemSettingsLoginItems()}.font(.caption)}
                if let error=login.errorMessage {Text(error).font(.caption2).foregroundStyle(.red).textSelection(.enabled)}
            }}
            Surface{VStack(alignment:.leading,spacing:9){
                Text(tr("Состав главного меню","Main menu sections")).font(.headline)
                Text(tr("Скрывай разделы и меняй порядок стрелками.","Hide sections and change their order with the arrows.")).font(.caption2).foregroundStyle(.secondary)
                ForEach(MenuLayout.ordered(menuOrder),id:\.self){raw in
                    if let item=MonitorSection(rawValue:raw){
                        HStack{
                            Toggle(item.title,isOn:Binding(get:{!MenuLayout.hidden(menuHidden).contains(raw)},set:{visible in var values=MenuLayout.hidden(menuHidden);if visible{values.remove(raw)}else{values.insert(raw)};menuHidden=MenuLayout.encodedHidden(values)}))
                            Spacer(minLength:8)
                            Button{menuOrder=MenuLayout.moved(menuOrder,section:raw,offset:-1)}label:{Image(systemName:"chevron.up")}.disabled(MenuLayout.ordered(menuOrder).first==raw).help(tr("Выше","Move up"))
                            Button{menuOrder=MenuLayout.moved(menuOrder,section:raw,offset:1)}label:{Image(systemName:"chevron.down")}.disabled(MenuLayout.ordered(menuOrder).last==raw).help(tr("Ниже","Move down"))
                        }.font(.system(size:11))
                    }
                }
            }}
            Surface{VStack(alignment:.leading,spacing:14){Text(tr("Оформление","Appearance")).font(.headline);Picker(tr("Тема","Theme"),selection:$theme){Text(tr("Система","System")).tag("system");Text(tr("Светлая","Light")).tag("light");Text(tr("Темная","Dark")).tag("dark")}.labelsHidden().pickerStyle(.segmented);Picker(tr("Язык","Language"),selection:$language){Text("Русский").tag("ru");Text("English").tag("en")}.labelsHidden().pickerStyle(.segmented)}}
            Surface{VStack(alignment:.leading,spacing:10){Label(tr("Бережный режим","Lightweight by design"),systemImage:"leaf").font(.headline).foregroundStyle(.green);Text(tr("Меню закрыто: базовые показатели раз в 5 секунд. Меню открыто: раз в 2 секунды. Основные температуры — только при открытом меню, полный список — по запросу. Во сне Mac опрос остановлен.","Menu closed: basic readings every 5 seconds. Open: every 2 seconds. Main temperatures are read only while the menu is open; the full inventory is on demand. Sampling stops during sleep.")).font(.callout);Divider();Text(tr("До часа графиков только в памяти. Без аккаунтов, базы и телеметрии.","Up to one hour of charts in memory only. No accounts, database or telemetry.")).font(.caption).foregroundStyle(.secondary)}}
            Toggle(tr("Внешний IP и флаг страны","Public IP and country flag"),isOn:$publicIP).onChange(of:publicIP){changed()}
            Text(tr("ipwho.is видит IP запроса. Датчики и процессы не передаются; без cookies и записи IP на диск. Проверка раз в 15 минут при открытом меню и при смене сети.","ipwho.is sees the request IP. No sensor or process data is sent; no cookies or IP stored on disk. Checks every 15 minutes while open and when the network changes.")).font(.caption2).foregroundStyle(.secondary)
            Text((Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "—")+" · "+tr("Локальная сборка","Local build")).font(.caption2).foregroundStyle(.tertiary)
        }.padding(20)}.frame(width:420,height:580).background(.regularMaterial).onChange(of:theme){changed()}.onChange(of:language){changed()}.onAppear{login.refresh()}.onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)){_ in login.refresh()}
    }
    private var loginStateText:String {
        switch login.state {
        case .enabled:return tr("Включено в macOS для этого пользователя.","Enabled in macOS for this user.")
        case .notRegistered:return tr("Выключено. Можно включить здесь или в настройках macOS.","Off. Enable here or in macOS settings.")
        case .requiresApproval:return tr("macOS ожидает подтверждения в настройках объектов входа.","macOS requires approval in Login Items settings.")
        case .notFound:return tr("macOS не нашла приложение для запуска. Проверь установку в «Программы».","macOS cannot find the login item. Check the app in Applications.")
        case .unknown:return tr("Состояние автозапуска недоступно.","Login item status is unavailable.")
        }
    }
}

struct SensorLine:View {
    let reading:SensorReading
    var compact=false
    var body:some View {
        HStack(spacing:7){
            VStack(alignment:.leading,spacing:2){Text(reading.title).lineLimit(1);if reading.unit=="rpm"{Text(reading.fanState).font(.system(size:9)).foregroundStyle(.secondary)}}
            Spacer(minLength:2)
            Text(reading.text).monospacedDigit().foregroundStyle(reading.value==nil ? .secondary:.primary)
            if !compact {GeometryReader{g in ZStack(alignment:.leading){RoundedRectangle(cornerRadius:3).fill(Color.primary.opacity(0.09));RoundedRectangle(cornerRadius:3).fill(reading.unit=="rpm" ? Color.green:Color.cyan).frame(width:g.size.width*min(1,max(0,(reading.value ?? 0)/(reading.unit=="rpm" ? 6000:100))))}}.frame(width:48,height:9)}
        }.font(.system(size:compact ? 11:12)).help(reading.explanation+"\n"+reading.sources.joined(separator:" · ")).accessibilityElement(children:.combine)
    }
}
