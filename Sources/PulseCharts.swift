import SwiftUI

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
            let inset:CGFloat=compact ? 2.5 : section == .cpu ? 0:4
            let span=max(1,width-2*inset)
            let x=(state.pointerX ?? previewFraction.map{$0*width}).map{max(0,min(span,$0-inset))}
            let point=x.flatMap{width>0 ? ChartHit.nearest(points,fraction:Double($0/span),minutes:minutes):nil}
            ZStack(alignment:.topLeading) {
                Color.clear.contentShape(Rectangle())
                if let point,let end=points.last?.date,width>0 {
                    let lineX=inset+span*CGFloat(1+point.date.timeIntervalSince(end)/Double(minutes*60))
                    Rectangle().fill(Color.primary.opacity(0.35)).frame(width:1,height:proxy.size.height).offset(x:lineX)
                    let boxWidth:CGFloat = compact ? min(151,width+19):184
                    let vertical:CGFloat = compact ? (section == .cpu ? (proxy.size.height<=24 ? -62 : -15) : -23):2
                    let left=compact ? (width-boxWidth)/2 : max(0,min(width-boxWidth,lineX > width/2 ? lineX-boxWidth-6:lineX+6))
                    ChartTooltip(point:point,section:section).frame(width:boxWidth,alignment:.leading).fixedSize(horizontal:false,vertical:true).offset(x:left,y:vertical)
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
        let ink=PulseInk(colorScheme)
        VStack(alignment:.leading,spacing:4){
            Text(point.date.formatted(date:.omitted,time:.standard)).foregroundStyle(.secondary)
            switch section {
            case .cpu:
                detail(tr("CPU всего","CPU total"),Format.percent(point.cpu),.primary)
                detail(tr("Пользователь","User"),Format.percent(point.cpuUser),ink.tint(.cpu))
                detail(tr("Система","System"),Format.percent(point.cpuSystem),ink.up)
            case .memory:detail(tr("Память","Memory"),Format.percent(point.memory),ink.violet)
            case .network:detail(tr("Загрузка ↓","Download ↓"),Format.networkRate(point.download),ink.down);detail(tr("Отправка ↑","Upload ↑"),Format.networkRate(point.upload),ink.up)
            case .disks:detail(tr("Запись ↓","Write ↓"),Format.rate(point.write),ink.down);detail(tr("Чтение ↑","Read ↑"),Format.rate(point.read),ink.up)
            default:EmptyView()
            }
        }.font(.system(size:11,weight:.medium)).monospacedDigit().padding(8)
            .background(ink.panel,in:RoundedRectangle(cornerRadius:11))
            .overlay(RoundedRectangle(cornerRadius:11).stroke(Color.primary.opacity(0.16),lineWidth:0.7))
            .shadow(color:.black.opacity(colorScheme == .dark ? 0.25:0.12),radius:5,y:2)
            .allowsHitTesting(false)
    }
    private func detail(_ title:String,_ value:String,_ color:Color)->some View {HStack(spacing:5){Text(title).foregroundStyle(color).lineLimit(1);Spacer(minLength:2);Text(value).lineLimit(1).minimumScaleFactor(0.7)}}
}
// Open dials keep the absolute percentage legible even when the colour
// cannot be seen. Only the path and the marker depend on the sample.
struct PulseDial: View {
    let section: MonitorSection
    let percent: Double?
    let caption: String
    @Environment(\.colorScheme) var scheme
    var body: some View {
        let ink=PulseInk(scheme)
        ZStack {
            Canvas { ctx,size in
                let r=size.width/2-6, center=CGPoint(x:size.width/2,y:r+6)
                func position(_ t:Double,_ radius:CGFloat) -> CGPoint {
                    let a=(135+t*270)*Double.pi/180
                    return CGPoint(x:center.x+cos(a)*radius,y:center.y+sin(a)*radius)
                }
                func arc(_ t:Double) -> Path {
                    var path=Path()
                    path.addArc(center:center,radius:r,startAngle:.degrees(135),endAngle:.degrees(135+270*t),clockwise:false)
                    return path
                }
                let stroke=StrokeStyle(lineWidth:8,lineCap:.round)
                ctx.stroke(arc(1),with:.color(ink.faint),style:stroke)
                var ticks=Path()
                for n in 0...40 {
                    let t=Double(n)/40
                    ticks.move(to:position(t,r-8))
                    ticks.addLine(to:position(t,r-(n%5==0 ? 13:10.5)))
                }
                ctx.stroke(ticks,with:.color(ink.label.opacity(0.65)),lineWidth:0.85)
                guard let percent, percent.isFinite, percent>=0 else{return}
                let f=min(1,percent/100)
                let colors=ink.ramp(section)
                if f>0 {
                    ctx.stroke(arc(f),with:.linearGradient(Gradient(colors:colors),startPoint:position(0,r),
                                                           endPoint:position(max(f,0.22),r)),style:stroke)
                }
                let point=position(f,r)
                ctx.fill(Path(ellipseIn:CGRect(x:point.x-4.3,y:point.y-4.3,width:8.6,height:8.6)),with:.color(colors.last ?? ink.text))
                ctx.fill(Path(ellipseIn:CGRect(x:point.x-2.25,y:point.y-2.25,width:4.5,height:4.5)),with:.color(.white))
            }
            Text(Format.percent(percent)).font(.system(size:25,weight:.semibold,design:.rounded))
                .monospacedDigit().foregroundStyle(ink.text).lineLimit(1).minimumScaleFactor(0.7)
                .frame(width:84).offset(y:6)
            Text(caption).font(.system(size:10.5,weight:.medium)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.8).frame(width:88).foregroundStyle(ink.label).offset(y:29)
        }.frame(width:126,height:110).accessibilityElement(children:.combine)
    }
}

// One renderer for overview and detail so the same signal always has the
// same colour. A nil reading or a break closes the fill at the last real point.
private struct TracePlot: View {
    let samples:[LivePoint]
    let section:MonitorSection
    let minutes:Int
    let compact:Bool
    @Environment(\.colorScheme) var scheme
    private func value(_ p:LivePoint,_ series:Int)->Double? {
        switch section {
        case .cpu: return p.cpu
        case .memory: return p.memory
        case .network: return series==0 ? p.download:p.upload
        case .disks: return series==0 ? p.write:p.read
        default:return nil
        }
    }
    var body:some View {
        let ink=PulseInk(scheme)
        let pair=section == .network || section == .disks
        let peak=pair ? samples.reduce(1.0){max($0,value($1,0) ?? 0,value($1,1) ?? 0)} : 100
        Canvas { ctx,size in
            let inset:CGFloat=compact ? 2.5:4
            let height=size.height-inset*2
            if !compact {
                var grid=Path()
                for i in 0...4 {
                    let y=inset+height*CGFloat(i)/4
                    grid.move(to:CGPoint(x:0,y:y));grid.addLine(to:CGPoint(x:size.width,y:y))
                }
                ctx.stroke(grid,with:.color(ink.faint),style:StrokeStyle(lineWidth:0.75,dash:[3,4]))
            }
            guard let end=samples.last?.date, height>0 else{return}
            for series in 0..<(pair ? 2:1) {
                let tint=pair ? (series==0 ? ink.down:ink.up) : ink.tint(section)
                var line=Path(),fill=Path()
                var first:CGPoint?,last:CGPoint?,segment:Int?
                func seal() {
                    guard let a=first,let b=last else{return}
                    fill.addLine(to:CGPoint(x:b.x,y: size.height))
                    fill.addLine(to:CGPoint(x:a.x,y: size.height))
                    fill.closeSubpath()
                    first=nil;last=nil
                }
                for p in samples {
                    guard let v=value(p,series),v.isFinite,v>=0 else{seal();continue}
                    if segment != p.segment {seal();segment=p.segment}
                    let point=CGPoint(x:inset+(size.width-inset*2)*max(0,min(1,1+p.date.timeIntervalSince(end)/Double(minutes*60))),
                                      y:inset+height*(1-min(1,v/peak)))
                    if first==nil {line.move(to:point);fill.move(to:point);first=point}
                    else {line.addLine(to:point);fill.addLine(to:point)}
                    last=point
                }
                let tip=last
                seal()
                let colors=[tint.opacity(ink.dark ? 0.26:0.19),tint.opacity(0.008)]
                ctx.fill(fill,with:.linearGradient(Gradient(colors:colors),startPoint:.zero,endPoint:CGPoint(x:0,y:size.height)))
                ctx.stroke(line,with:.color(tint),style:StrokeStyle(lineWidth:compact ? 1.4:1.9,lineCap:.round,lineJoin:.round))
                if let p=tip {
                    let r:CGFloat=compact ? 2.35:3.75
                    let marker=Path(ellipseIn:CGRect(x:p.x-r,y:p.y-r,width:2*r,height:2*r))
                    ctx.fill(marker,with:.color(tint))
                    if !compact {ctx.stroke(marker,with:.color(ink.panel),lineWidth:1)}
                }
            }
        }
    }
}
struct MiniGraph:View {
    let points:[LivePoint],section:MonitorSection
    var minutes=10
    var body:some View {
        let filtered=HistoryWindow.recent(points,minutes:minutes)
        TracePlot(samples:filtered,section:section,minutes:minutes,compact:false).frame(height:106)
            .overlay{ChartHoverOverlay(points:filtered,section:section,minutes:minutes)}
            .accessibilityLabel(tr("История измерений","Measurement history"))
    }
}
struct OverviewChart:View {
    let points:[LivePoint],section:MonitorSection
    var previewFraction:CGFloat? = nil
    var body:some View {
        let recent=HistoryWindow.recent(points,minutes:2)
        TracePlot(samples:recent,section:section,minutes:2,compact:true)
            .overlay{ChartHoverOverlay(points:recent,section:section,minutes:2,previewFraction:previewFraction,compact:true)}
            .accessibilityLabel(tr("Последние 2 минуты","Last 2 minutes"))
    }
}

struct CPUHistoryChart:View {
    let points:[LivePoint],minutes:Int
    @Environment(\.colorScheme) var scheme
    var body:some View {
        let recent=HistoryWindow.recent(points,minutes:minutes)
        let ink=PulseInk(scheme)
        Canvas { ctx,size in
            for i in 0...4 {
                let y=size.height*CGFloat(i)/4
                var line=Path();line.move(to:CGPoint(x:0,y:y));line.addLine(to:CGPoint(x:size.width,y:y))
                ctx.stroke(line,with:.color(ink.faint),style:StrokeStyle(lineWidth:0.75,dash:[3,4]))
            }
            guard let end=recent.last?.date else{return}
            let width=max(0.7,min(5,size.width*1.65/Double(minutes*60)))
            var userBars=Path(),systemBars=Path()
            for p in recent {
                guard let user=p.cpuUser,let system=p.cpuSystem,user.isFinite,system.isFinite,user>=0,system>=0 else{continue}
                let x=(size.width-width)*CGFloat(1+p.date.timeIntervalSince(end)/Double(minutes*60))
                let u=CGFloat(min(100,user)/100)*size.height
                let s=CGFloat(min(100-min(100,user),system)/100)*size.height
                userBars.addRect(CGRect(x:x,y:size.height-u,width:width,height:u))
                systemBars.addRect(CGRect(x:x,y:size.height-u-s,width:width,height:s))
            }
            ctx.fill(userBars,with:.color(ink.tint(.cpu)))
            ctx.fill(systemBars,with:.color(ink.up))
        }.frame(height:106).overlay{ChartHoverOverlay(points:recent,section:.cpu,minutes:minutes)}
        .accessibilityLabel(tr("Загрузка CPU пользователем и системой","CPU usage by user and system"))
    }
}
