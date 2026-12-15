import SwiftUI
import AppKit
import ServiceManagement

struct SettingsView:View {
    var changed:()->Void,close:()->Void
    @AppStorage("language") private var language="ru"
    @AppStorage("theme") private var theme="system"
    @AppStorage("publicIP") private var publicIP=true
    @AppStorage("menuOrder") private var menuOrder=""
    @AppStorage("menuHidden") private var menuHidden=""
    @StateObject private var login=LoginItemController()
    @Environment(\.colorScheme) var scheme
    private var ink:PulseInk { PulseInk(scheme) }
    @AppStorage("compactOverview") private var compact=false
    @AppStorage("hoverDetails") private var hoverDetails=true
    #if MACPULSE_PREVIEW
    var rendering=false
    var previewContents:Self {var v=self;v.rendering=true;return v}
    #endif

    var body:some View {
        VStack(spacing:0) {
            HStack(spacing:10) {
                PulseMark()
                Text(tr("Настройки","Settings")).font(.system(size:18,weight:.semibold))
                Spacer()
                ToolButton(icon:"xmark",label:tr("Закрыть настройки","Close settings"),action:close)
            }.padding(.horizontal,18).frame(height:52)
            #if MACPULSE_PREVIEW
            if rendering { groups } else {ScrollView {groups}}
            #else
            ScrollView {groups}
            #endif
        }.frame(width:PulseLayout.detail).background(PanelPaper()).foregroundStyle(ink.text)
        .onChange(of:theme){changed()}.onChange(of:language){changed()}.onChange(of:publicIP){changed()}
        .onAppear{login.refresh()}
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)){_ in login.refresh()}
    }

    private func selection(_ key:Binding<String>,_ options:[String])->Binding<Int> {
        Binding(get:{options.firstIndex(of:key.wrappedValue) ?? 0},set:{key.wrappedValue=options[$0]})
    }
    private var groups:some View {
        VStack(alignment:.leading,spacing:10) {
            Surface(tint:ink.tint(.cpu)) {
                VStack(alignment:.leading,spacing:13) {
                    HStack {
                        Text(tr("Тема","Theme"))
                        Spacer()
                        PulsePicker(labels:[tr("Система","System"),tr("Светлая","Light"),tr("Тёмная","Dark")],
                                    index:selection($theme,["system","light","dark"]),title:tr("Тема","Theme")).frame(width:245)
                    }
                    HStack {
                        Text(tr("Язык","Language"))
                        Spacer()
                        PulsePicker(labels:["Русский","English"],index:selection($language,["ru","en"]),
                                    title:tr("Язык","Language")).frame(width:245)
                    }
                    Divider()
                    switchRow(tr("Компактная сводка","Compact overview"),$compact)
                    switchRow(tr("Открывать разделы при наведении","Open details on hover"),$hoverDetails)
                }
            }
            Surface {
                VStack(alignment:.leading,spacing:10) {
                    Text(tr("Разделы в меню","Menu sections")).font(.system(size:14,weight:.semibold))
                    let sections=MenuLayout.ordered(menuOrder)
                    ForEach(sections,id:\.self) { raw in
                        if let item=MonitorSection(rawValue:raw) {
                            HStack(spacing:10) {
                                SectionHeading(section:item)
                                Spacer()
                                move(raw,-1).disabled(sections.first==raw)
                                move(raw,1).disabled(sections.last==raw)
                                Toggle(item.title,isOn:visibility(raw)).toggleStyle(.switch).labelsHidden().controlSize(.small)
                            }
                        }
                    }
                    Divider()
                    Button(tr("Вернуть все разделы и исходный порядок","Show all and reset order")) {
                        menuHidden="";menuOrder=""
                    }.buttonStyle(.plain).foregroundStyle(ink.tint(.cpu))
                }
            }
            Surface {
                VStack(alignment:.leading,spacing:9) {
                    switchRow(tr("Запускать при входе в macOS","Launch at login"),
                              Binding(get:{login.requested},set:{login.setEnabled($0)}))
                    note(loginStateText)
                    if login.state == .requiresApproval {
                        Button(tr("Открыть настройки входа","Open Login Items settings")){SMAppService.openSystemSettingsLoginItems()}
                    }
                    if let error=login.errorMessage {Text(error).font(.caption).foregroundStyle(.red).textSelection(.enabled)}
                    Divider()
                    switchRow(tr("Внешний IP и флаг страны","Public IP and country flag"),$publicIP)
                    note(tr("При открытом меню проверяем IP через ipwho.is раз в 15 минут и при смене сети. Сервис видит адрес запроса. MacPulse не сохраняет его на диске.","Checks ipwho.is every 15 minutes while open and after network changes. The service sees your IP. MacPulse does not save it to disk."))
                }
            }
            Surface {
                VStack(alignment:.leading,spacing:7) {
                    Label(tr("Сбор показаний","Sampling"),systemImage:"leaf").font(.headline).foregroundStyle(ink.green)
                    note(tr("При открытом меню обновляем показатели раз в 2 секунды, в фоне раз в 5 секунд. Во сне сбор приостанавливается. История за последний час хранится только в памяти.","Readings update every 2 seconds while open, every 5 in the background. Collection pauses during sleep. The last hour of history stays in memory only."))
                    let version=Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "—"
                    let build=Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? "—"
                    Text("MacPulse \(version)  ·  "+tr("Сборка ","Build ")+build)
                        .font(.system(size:11,weight:.medium)).foregroundStyle(ink.label)
                }
            }
        }.font(.system(size:12.5,weight:.medium)).padding(.horizontal,13).padding(.bottom,13)
    }
    private func note(_ text:String)->some View {
        Text(text).font(.system(size:11.5)).foregroundStyle(ink.label).fixedSize(horizontal:false,vertical:true)
    }
    private func visibility(_ id:String)->Binding<Bool> {
        Binding(get:{!MenuLayout.hidden(menuHidden).contains(id)},set:{visible in
            var values=MenuLayout.hidden(menuHidden)
            if visible {values.remove(id)} else {values.insert(id)}
            menuHidden=MenuLayout.encodedHidden(values)
        })
    }
    private func switchRow(_ title:String,_ flag:Binding<Bool>)->some View {
        HStack {
            Text(title)
            Spacer()
            Toggle(title,isOn:flag).toggleStyle(.switch).labelsHidden().controlSize(.small)
        }
    }
    private func move(_ raw:String,_ by:Int)->some View {
        Button {menuOrder=MenuLayout.moved(menuOrder,section:raw,offset:by)} label:{
            Image(systemName:by<0 ? "chevron.up":"chevron.down").font(.system(size:11,weight:.semibold))
                .frame(width:23,height:23).contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(ink.label)
            .accessibilityLabel((MonitorSection(rawValue:raw)?.title ?? "")+" "+(by<0 ? tr("выше","up"):tr("ниже","down")))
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

