import SwiftUI

struct TransferTable: View {
    let first:String
    let second:String
    let incoming:String
    let outgoing:String
    @Environment(\.colorScheme) var scheme
    var body:some View {
        let ink=PulseInk(scheme)
        HStack(spacing:8) {
            pair("arrow.down",first,incoming,ink.down)
            pair("arrow.up",second,outgoing,ink.up)
        }
    }
    private func pair(_ icon:String,_ title:String,_ value:String,_ tint:Color)->some View {
        VStack(alignment:.leading,spacing:4) {
            HStack(spacing:4) {
                Image(systemName:icon).foregroundStyle(tint)
                Text(title).foregroundStyle(PulseInk(scheme).label)
            }.font(.system(size:11,weight:.medium))
            Text(value).font(.system(size:17,weight:.semibold,design:.rounded)).monospacedDigit()
        }.frame(maxWidth:.infinity,alignment:.leading).lineLimit(1).minimumScaleFactor(0.8)
            .accessibilityElement(children:.combine)
    }
}

struct LinkComparisonView:View {
    @ObservedObject var monitor: Monitor
    @Environment(\.colorScheme) var scheme
    private var ink:PulseInk { PulseInk(scheme) }

    var body:some View {
        let trial=monitor.measurement
        let live=trial.active
        let ready=trial.phase == .complete
        let link=monitor.current?.network()
        Surface(tint: live ? ink.down:nil) {
            VStack(alignment:.leading,spacing:10) {
                HStack {
                    Label(tr("Замер за 30 секунд","30-second sample"),systemImage:"stopwatch")
                        .font(.system(size:13,weight:.semibold))
                    Spacer(minLength:4)
                    if live {
                        Button(tr("Отменить","Cancel")) {monitor.resetMeasurement()}.controlSize(.small)
                    } else {
                        Button(ready ? tr("Повторить","Repeat"):tr("Начать","Start")) {monitor.measureLink()}
                            .controlSize(.small).disabled(monitor.paused || link?.volume == nil)
                    }
                }
                if live {
                    PulseBar(fraction:trial.elapsed/30,colors:ink.ramp(.cpu))
                    Text(trial.phase == .waiting ? tr("Ждём первый замер…","Waiting for a baseline…") :
                         tr("Измеряем ","Measuring ")+trial.adapter+" · "+Format.number(trial.elapsed,0)+tr(" с. Меню можно закрыть."," s. You can close the menu."))
                        .font(.system(size:11.5)).foregroundStyle(ink.label)
                } else if ready {
                    TransferTable(first:tr("Средняя загрузка","Mean download"),second:tr("Средняя отправка","Mean upload"),
                                  incoming:Format.networkRate(trial.averageDown),outgoing:Format.networkRate(trial.averageUp))
                    HStack {
                        Text(tr("Пик","Peak"));Spacer()
                        Text("↓ "+Format.networkRate(trial.peakDown)).foregroundStyle(ink.down)
                        Spacer();Text("↑ "+Format.networkRate(trial.peakUp)).foregroundStyle(ink.up)
                    }.font(.system(size:12,weight:.medium)).monospacedDigit()
                    HStack {
                        Text(trial.adapter+"  ·  "+Format.number(trial.elapsed)+tr(" с"," s"))
                        Spacer()
                        Button(tr("Скрыть результат","Dismiss")) {monitor.resetMeasurement()}.buttonStyle(.plain)
                    }.font(.system(size:11)).foregroundStyle(ink.label)
                } else {
                    Text(trial.phase == .interrupted ? tr("Замер прерван. Изменилось подключение или сбор данных остановился.","Measurement interrupted by a link change or a gap in sampling.")
                       : tr("Запусти перед Speedtest. Считаем весь трафик основного подключения, включая локальную сеть. Меню можно закрыть.","Start before Speedtest. Measures all traffic on the main link, including LAN. You can close the menu."))
                        .font(.system(size:11.5)).foregroundStyle(ink.label).fixedSize(horizontal:false,vertical:true)
                }
            }
        }
    }
}

struct PhysicalDisksView: View {
    let disks:[LiveDisk]
    let names:[String:[String]]
    @Binding var mode:Int
    @Environment(\.colorScheme) var scheme
    var body:some View {
        let ink=PulseInk(scheme)
        let total=mode==1
        Surface {
            VStack(alignment:.leading,spacing:11) {
                HStack(spacing:6) {
                    Text(tr("Накопители","Physical disks")).font(.system(size:14,weight:.semibold))
                    Spacer(minLength:2)
                    PulsePicker(labels:[tr("Скорость","Speed"),tr("Объём","Volume")],index:$mode,
                                title:tr("Показатели накопителей","Disk readings")).frame(width:161)
                }
                if disks.isEmpty {
                    Text(tr("Скорость недоступна","Throughput unavailable")).foregroundStyle(ink.label).font(.caption)
                } else {
                    HStack(spacing:6) {
                        Text(tr("Диск","Disk")).foregroundStyle(ink.label)
                        Spacer(minLength:1)
                        Text("↓ "+tr("Запись","Write")).foregroundStyle(ink.down).frame(width:99,alignment:.trailing)
                        Text("↑ "+tr("Чтение","Read")).foregroundStyle(ink.up).frame(width:99,alignment:.trailing)
                    }.font(.system(size:11,weight:.semibold))
                    ForEach(disks) { disk in
                        let titles=names[disk.name] ?? []
                        let title=titles.joined(separator:", ")
                        HStack(spacing:6) {
                            VStack(alignment:.leading,spacing:1) {
                                Text(title.isEmpty ? disk.name:title).font(.system(size:12,weight:.medium))
                                    .lineLimit(1).truncationMode(.middle).help((titles+[disk.name]).joined(separator:" · "))
                                if !title.isEmpty {Text(disk.name).font(.system(size:10.5)).foregroundStyle(ink.label)}
                            }
                            Spacer(minLength:0)
                            Text(total ? Format.transferred(disk.volume?.outgoing):Format.rate(disk.write))
                                .frame(width:99,alignment:.trailing)
                            Text(total ? Format.transferred(disk.volume?.incoming):Format.rate(disk.read))
                                .frame(width:99,alignment:.trailing)
                        }.font(.system(size:12,weight:.semibold,design:.rounded)).monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.8).accessibilityElement(children:.combine)
                    }
                }
                if total {
                    Text(tr("Объём за непрерывное наблюдение. После паузы, сна или переподключения отсчёт начинается заново.","Bytes during continuous monitoring. Pause, sleep or reconnect starts a new count."))
                        .font(.system(size:11)).foregroundStyle(ink.label).fixedSize(horizontal:false,vertical:true)
                }
            }
        }
    }
}
