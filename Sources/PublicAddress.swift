import Foundation
import Darwin

struct PublicAddress:Equatable {
    let ip:String,country:String?,checked:Date
    var flag:String {guard let country else{return "🌐"};return String(String.UnicodeScalarView(country.unicodeScalars.compactMap{UnicodeScalar(127397+$0.value)}))}
    static func decode(_ data:Data,now:Date=Date())->Self? {
        guard data.count<=4096,let object=try? JSONSerialization.jsonObject(with:data) as? [String:Any],let ip=object["ip"] as? String,ip.utf8.count<=45 else{return nil}
        var ipv4=in_addr(),ipv6=in6_addr()
        guard inet_pton(AF_INET,ip,&ipv4)==1 || inet_pton(AF_INET6,ip,&ipv6)==1 else{return nil}
        guard object["success"] as? Bool == true else{return nil}
        let code=(object["country_code"] as? String)?.uppercased()
        let country=code.flatMap{$0.utf8.count==2 && Locale.Region.isoRegions.contains(Locale.Region($0)) ? $0:nil}
        return Self(ip:ip,country:country,checked:now)
    }
}
struct AddressPolicy {
    var nextAutomatic = -Double.infinity,lastAttempt = -Double.infinity
    mutating func shouldStart(now:Double,manual:Bool)->Bool {
        guard now-lastAttempt>=10,manual || now>=nextAutomatic else{return false}
        lastAttempt=now;nextAutomatic=now+60;return true
    }
    mutating func succeeded(now:Double){nextAutomatic=now+900}
    mutating func networkChanged(){nextAutomatic = -.infinity}
}
// Main-queue owner + delegate. Bounded, ephemeral HTTPS request; no redirects,
// cookies, credentials, persistent cache, identifiers, sensor values or process names.
final class PublicAddressReader:NSObject,URLSessionDataDelegate {
    var onUpdate:((PublicAddress?,String,Bool)->Void)?
    private(set) var address:PublicAddress?
    private var status="",active=false,enabled=true,route:String?
    private var policy=AddressPolicy(),body=Data(),task:URLSessionDataTask?,session:URLSession?
    func setActive(_ value:Bool,enabled:Bool=true){
        let wasEnabled=self.enabled
        active=value;self.enabled=enabled
        if enabled && !wasEnabled {policy.networkChanged();status=""}
        if (!value || !enabled) && task != nil {cancel();status=address==nil ? tr("Ожидаем проверку IP…","Waiting for IP lookup…"):"";publish()}
        if !enabled {address=nil;status=tr("Проверка внешнего IP выключена","Public IP lookup is off");publish()}
    }
    func consider(route:String,manual:Bool=false){
        guard active,enabled else{return}
        if let old=self.route,old != route {cancel();address=nil;policy.networkChanged();status="";publish()}
        self.route=route
        guard task==nil,policy.shouldStart(now:ProcessInfo.processInfo.systemUptime,manual:manual) else{return}
        status=tr("Проверяем внешний IP…","Checking public IP…")
        let config=URLSessionConfiguration.ephemeral
        config.urlCache=nil;config.httpCookieStorage=nil;config.urlCredentialStorage=nil
        config.httpShouldSetCookies=false;config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest=5;config.timeoutIntervalForResource=7;config.waitsForConnectivity=false
        let session=URLSession(configuration:config,delegate:self,delegateQueue:.main)
        self.session=session;body=Data()
        var request=URLRequest(url:URL(string:"https://ipwho.is/?fields=success,ip,country_code")!)
        request.setValue("application/json",forHTTPHeaderField:"Accept")
        request.setValue("MacPulse/0.1.1",forHTTPHeaderField:"User-Agent")
        task=session.dataTask(with:request);task?.resume();publish()
    }
    func refresh(){if let route{consider(route:route,manual:true)}}
    func cancel(){task?.cancel();task=nil;session?.invalidateAndCancel();session=nil;body=Data()}
    private func publish(){onUpdate?(address,status,task != nil)}
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,completionHandler:@escaping(URLRequest?)->Void){completionHandler(nil)}
    func urlSession(_ session:URLSession,dataTask:URLSessionDataTask,didReceive response:URLResponse,completionHandler:@escaping(URLSession.ResponseDisposition)->Void){
        guard dataTask === task,let http=response as? HTTPURLResponse,http.statusCode==200,response.expectedContentLength<=4096 else{completionHandler(.cancel);return}
        completionHandler(.allow)
    }
    func urlSession(_ session:URLSession,dataTask:URLSessionDataTask,didReceive data:Data){
        guard dataTask === task else{return}
        guard body.count+data.count<=4096 else{dataTask.cancel();return};body.append(data)
    }
    func urlSession(_ session:URLSession,task:URLSessionTask,didCompleteWithError error:Error?){
        guard task === self.task else{return}
        self.task=nil;self.session=nil;session.finishTasksAndInvalidate()
        if error==nil,let result=PublicAddress.decode(body){address=result;policy.succeeded(now:ProcessInfo.processInfo.systemUptime);status=""}
        else {status=tr("Внешний IP недоступен","Public IP unavailable")}
        body=Data();if active && enabled{publish()}
    }
}
