import Foundation
import Combine
import ServiceManagement

enum LoginItemState:String { case enabled,notRegistered,requiresApproval,notFound,unknown }
protocol LoginItemManaging {
    var state:LoginItemState {get}
    func register() throws
    func unregister() throws
}
struct SystemLoginItem:LoginItemManaging {
    var state:LoginItemState {
        switch SMAppService.mainApp.status {
        case .enabled:return .enabled
        case .notRegistered:return .notRegistered
        case .requiresApproval:return .requiresApproval
        case .notFound:return .notFound
        @unknown default:return .unknown
        }
    }
    func register() throws {try SMAppService.mainApp.register()}
    func unregister() throws {try SMAppService.mainApp.unregister()}
}
final class LoginItemController:ObservableObject {
    private let service:any LoginItemManaging
    @Published private(set) var state:LoginItemState
    @Published private(set) var errorMessage:String?
    init(service:any LoginItemManaging=SystemLoginItem()) {self.service=service;self.state=service.state}
    var requested:Bool {state == .enabled || state == .requiresApproval}
    func refresh(){state=service.state}
    func setEnabled(_ enabled:Bool){
        errorMessage=nil;refresh()
        if enabled && state == .enabled{return}
        if !enabled && state == .notRegistered{return}
        do {if enabled{try service.register()}else{try service.unregister()}}
        catch {errorMessage=error.localizedDescription}
        refresh()
    }
}
