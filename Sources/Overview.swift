import SwiftUI
import AppKit

private struct SummaryHeights:PreferenceKey {
    static var defaultValue:[String:CGFloat]=[:]
    static func reduce(value:inout [String:CGFloat],nextValue:()->[String:CGFloat]) {
        value.merge(nextValue(),uniquingKeysWith:{_,new in new})
    }
}
private extension View {
    func summaryHeight(_ key:String)->some View {
        background(GeometryReader { proxy in Color.clear.preference(key:SummaryHeights.self,value:[key:proxy.size.height]) })
    }
}

struct SummaryView: View {
    @ObservedObject var monitor: Monitor
    var choose:(MonitorSection)->Void, settings:()->Void, close:()->Void
    var contentHeight:(CGFloat)->Void = {_ in}
    var hover:((MonitorSection?)->Void)? = nil
    @State private var hovered:MonitorSection?
    @AppStorage("menuOrder") private var menuOrder=""
    @AppStorage("menuHidden") private var menuHidden=""
    @AppStorage("compactOverview") private var compact=false
    @AppStorage("hoverDetails") private var hoverDetails=true
    @Environment(\.colorScheme) var scheme
    private var ink:PulseInk { PulseInk(scheme) }

    #if MACPULSE_PREVIEW
    var rendering=false
    var previewContents: Self {var v=self;v.rendering=true;return v}
    #endif
    var body:some View {
        #if MACPULSE_PREVIEW
        if rendering {
            VStack(spacing:0) { header;cards;footer }
                .frame(width:PulseLayout.overview).background(PanelPaper()).foregroundStyle(ink.text)
        } else { windowContents }
        #else
        windowContents
        #endif
    }

    private var windowContents:some View {
        VStack(spacing:0) {
            header.summaryHeight("header")
            ScrollView {
                cards.summaryHeight("content")
            }
            .scrollBounceBehavior(.basedOnSize)
            footer.summaryHeight("footer")
        }
        .frame(width:PulseLayout.overview).frame(maxHeight:.infinity)
        .background(PanelPaper()).foregroundStyle(ink.text)
        .onPreferenceChange(SummaryHeights.self) { heights in
            guard let header=heights["header"], let content=heights["content"], let footer=heights["footer"],
                  header>0,footer>0,content>=0 else{return}
            let total=header+content+footer
            if total.isFinite {contentHeight(ceil(total))}
        }
    }

    private var header:some View {
        HStack(spacing:9) {
            PulseMark()
            Text("MacPulse").font(.system(size:18,weight:.bold,design:.rounded))
            Spacer()
            PulseStatus(paused:monitor.paused)
            ToolButton(icon:"xmark",label:tr("Закрыть панель","Close panel"),action:close)
        }.padding(.horizontal,16).frame(height:52)
    }
    private var footer:some View {
        HStack(spacing:8) {
            ToolButton(icon:"gearshape",label:tr("Настройки","Settings"),action:settings)
            Text(tr("Работает ","Uptime ")+(monitor.current.map{Format.duration($0.uptime)} ?? "—"))
                .font(.system(size:11,weight:.medium)).monospacedDigit().foregroundStyle(ink.label).lineLimit(1)
            Spacer(minLength:4)
            ToolButton(icon:monitor.paused ? "play.fill":"pause.fill",
                       label:monitor.paused ? tr("Продолжить","Resume"):tr("Приостановить","Pause")) {monitor.paused.toggle()}
            ToolButton(icon:"power",label:tr("Завершить MacPulse","Quit MacPulse")) { NSApp.terminate(nil) }
        }.padding(.horizontal,15).frame(height:47)
    }

    private var cards:some View {
        let rows=MenuLayout.rows(menuOrder,hidden:menuHidden)
        return VStack(spacing:PulseLayout.gap) {
            if rows.isEmpty {
                Button(tr("Выбрать разделы в настройках","Choose sections in Settings"),action:settings)
                    .buttonStyle(.plain).padding(.vertical,12).frame(maxWidth:.infinity)
            }
            ForEach(rows,id:\.self) { row in
                HStack(spacing:PulseLayout.gap) {
                    ForEach(row,id:\.self) { raw in
                        if let item=MonitorSection(rawValue:raw) {
                            card(item,paired:row.count==2)
                                .zIndex(hovered==item ? 2:0)
                        }
                    }
                }.zIndex(row.contains(hovered?.rawValue ?? "") ? 2:0)
            }
        }.padding(.horizontal,11)
    }

    private func card(_ item:MonitorSection,paired:Bool) -> some View {
        let active=hovered==item || (hovered==nil && monitor.section==item)
        let accent=ink.tint(item)
        return Button {choose(item)} label: {
            VStack(alignment:.leading,spacing:compact ? 5:8) {
                HStack(spacing:6) {
                    SectionHeading(section:item)
                    Spacer(minLength:0)
                    annotation(item)
                        .font(.system(size:11,weight:.medium)).monospacedDigit().foregroundStyle(ink.label)
                        .lineLimit(1).truncationMode(.middle)
                    Image(systemName:"chevron.right").font(.system(size:10,weight:.semibold))
                        .foregroundStyle(active ? accent:ink.label.opacity(0.7)).accessibilityHidden(true)
                }
                switch item {
                case .cpu,.memory:usage(item,paired:paired)
                case .disks,.network:transfers(item)
                case .sensors:thermal
                case .battery:charge
                }
            }
            .padding(.horizontal,12).padding(.vertical,compact ? 8:11)
            .frame(maxWidth:.infinity,alignment:.leading)
            .background(PanelPlate(tint:accent,selected:active))
            .contentShape(RoundedRectangle(cornerRadius:15))
        }.buttonStyle(.plain)
        .onHover { inside in
            if inside {
                hovered=item
                if hoverDetails {hover?(item)}
            } else if hovered==item {
                hovered=nil
                hover?(nil)
            }
        }
        .accessibilityElement(children:.combine)
        .accessibilityHint(tr("Открыть подробности","Open details"))
    }

    @ViewBuilder private func annotation(_ item:MonitorSection)->some View {
        switch item {
        case .network:
            if let address=monitor.publicAddress {
                Text(address.flag+"  "+address.ip+(monitor.publicAddressStatus.isEmpty ? "":" · "+tr("кеш","cached")))
            } else if let name=monitor.current?.internetInterface { Text(name) }
        case .disks:
            if let count=monitor.current?.disks.count, count>0 {
                Text(tr("Всего · ","Total · ")+String(count))
            }
        case .sensors:
            if let fan=monitor.details.sensors.first(where:{$0.unit=="rpm" && $0.value.isFinite}) {
                Image(systemName:"fanblades.fill")
                Text(Format.number(fan.value,0)+tr(" об/мин"," rpm")).help(fan.name)
            }
        case .battery:
            if let b=monitor.details.battery {
                Text(b.status)
            }
        default: EmptyView()
        }
    }
    @ViewBuilder private func usage(_ item:MonitorSection,paired:Bool)->some View {
        let sample=monitor.current
        let isCPU=item == .cpu
        let value=isCPU ? sample?.cpu?.total:sample?.memory?.percent
        let caption=isCPU ? "Load "+Format.number(sample?.cpu?.load.first,2)
            : (sample?.memory.map{Format.memory($0.used)+" / "+Format.memory($0.total)} ?? "—")
        if paired && !compact {
            VStack(spacing:1) {
                PulseDial(section:item,percent:value,caption:caption)
                OverviewChart(points:monitor.history,section:item).frame(height:22)
            }.frame(maxWidth:.infinity)
        } else {
            HStack(spacing:10) {
                VStack(alignment:.leading,spacing:1) {
                    Text(Format.percent(value)).font(.system(size:22,weight:.semibold,design:.rounded))
                        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                    Text(caption).font(.system(size:10.5,weight:.medium)).foregroundStyle(ink.label).lineLimit(1).minimumScaleFactor(0.8)
                }
                if !paired {OverviewChart(points:monitor.history,section:item).frame(height:34)}
            }
            if paired {PulseBar(fraction:value.map{$0/100},colors:ink.ramp(item),height:4)}
        }
    }

    private func transfers(_ item:MonitorSection)->some View {
        let link=monitor.current?.network()
        let io=monitor.current?.diskTotals
        let net=item == .network
        let down=net ? Format.networkRate(link?.download):Format.rate(io?.write)
        let up=net ? Format.networkRate(link?.upload):Format.rate(io?.read)
        return HStack(spacing:10) {
            VStack(spacing:compact ? 3:6) {
                direction(true,net ? tr("Загрузка","Download"):tr("Запись","Write"),down)
                direction(false,net ? tr("Отправка","Upload"):tr("Чтение","Read"),up)
            }.frame(width:175)
            OverviewChart(points:monitor.history,section:item).frame(height:compact ? 32:39)
        }
    }
    private func direction(_ down:Bool,_ title:String,_ rate:String)->some View {
        let color=down ? ink.down:ink.up
        return HStack(spacing:4) {
            Image(systemName:down ? "arrow.down":"arrow.up").font(.system(size:11,weight:.bold)).foregroundStyle(color)
            Text(title).font(.system(size:11,weight:.medium)).foregroundStyle(ink.label)
            Spacer(minLength:2)
            Text(rate).font(.system(size:13,weight:.semibold,design:.rounded)).monospacedDigit().foregroundStyle(color)
        }.lineLimit(1).minimumScaleFactor(0.79).accessibilityElement(children:.combine)
    }

    private var thermal:some View {
        let values=SensorGuide.compact(monitor.details)
        return VStack(spacing:compact ? 4:8) {
            HStack(spacing:11) {
                temperature(values,"cpu-p",tr("CPU · P-ядра","CPU · P-cores"))
                temperature(values,"cpu-e",tr("CPU · E-ядра","CPU · E-cores"))
            }
            HStack(spacing:11) {
                temperature(values,"ane","Neural Engine")
                temperature(values,"battery",tr("Батарея","Battery"))
            }
            ForEach(values.filter{$0.unit=="rpm"}.dropFirst()) { fan in SensorLine(reading:fan,compact:true) }
        }
    }
    private func temperature(_ list:[SensorReading],_ id:String,_ name:String)->some View {
        let r=list.first{$0.id==id}
        return HStack(spacing:4) {
            Text(name).font(.system(size:11)).foregroundStyle(ink.label).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength:0)
            Text(r?.text ?? "—").font(.system(size:12,weight:.semibold,design:.rounded))
                .monospacedDigit().lineLimit(1).fixedSize()
        }.frame(maxWidth:.infinity).help(r?.title ?? name).accessibilityElement(children:.combine)
    }

    private var charge:some View {
        let b=monitor.details.battery
        return HStack(spacing:11) {
            Text(Format.percent(b?.percent)).font(.system(size:19,weight:.semibold,design:.rounded)).monospacedDigit()
            PulseBar(fraction:b?.percent.map{$0/100},colors:ink.ramp(.battery),height:8)
            if let b,let remaining=b.minutes,!b.fullCharge,(!b.external || b.charging) {
                Text(Format.duration(remaining*60)).font(.system(size:12,weight:.medium)).monospacedDigit().foregroundStyle(ink.label)
                    .help(b.charging ? tr("До полной зарядки","Time until full"):tr("Осталось по оценке macOS","Time left, estimated by macOS"))
            }
        }
    }
}

extension BatteryState {
    var status:String {
        fullCharge ? tr("Заряжена","Fully charged") : charging ? tr("Заряжается","Charging") :
        external ? tr("От сети","Power adapter") : tr("От батареи","On battery")
    }
}
