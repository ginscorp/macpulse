import AppKit
import CoreLocation
import Foundation

// No location updates are started. Authorization is requested only on a click.
@MainActor final class WiFiPermission:NSObject,ObservableObject,@preconcurrency CLLocationManagerDelegate {
    enum State {case initial,requesting,authorized,denied}
    @Published private(set) var state:State = .initial
    private var manager:CLLocationManager?
    func request(){
        if manager == nil {let value=CLLocationManager();value.delegate=self;manager=value}
        guard let manager else{return}
        switch manager.authorizationStatus {
        case .notDetermined:
            state = .requesting;NSApp.activate(ignoringOtherApps:true);manager.requestWhenInUseAuthorization()
        case .restricted,.denied:state = .denied
        case .authorizedAlways,.authorizedWhenInUse:state = .authorized
        @unknown default:state = .denied
        }
    }
    func locationManagerDidChangeAuthorization(_ manager:CLLocationManager){
        guard state != .initial else{return}
        switch manager.authorizationStatus {
        case .authorizedAlways,.authorizedWhenInUse:state = .authorized
        case .denied,.restricted:state = .denied
        default:break
        }
    }
}
