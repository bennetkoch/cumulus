import AppKit
import KonturCore
import SwiftUI

enum SharedPage:String,CaseIterable,Identifiable {
    case home="Start",agents="Agenten",entries="Buchungen",accounts="Konten",documents="Belege",plan="Boards",model="Szenarien"
    var id:String {rawValue}
    var icon:String {
        switch self {
        case .home:"house"
        case .entries:"list.bullet.rectangle"
        case .accounts:"building.columns"
        case .documents:"doc.text"
        case .plan:"square.grid.2x2"
        case .model:"slider.horizontal.3"
        case .agents:"point.3.connected.trianglepath.dotted"
        }
    }
}
enum FlowFilter:String,CaseIterable {
    case all="Alle",booked="Gebucht",pending="Vorgemerkt",review="Prüfen",spending="Ausgaben"
    func includes(_ t:SharedReport.Transaction)->Bool{
        switch self{case .all:true;case .booked:t.status=="booked";case .pending:t.status=="pending";case .review:t.status=="review";case .spending:t.isExpense}
    }
}
enum SheetKind {
    case appearance,target,priorities,transaction(String),label(String),budget(Int,String),goal(Int),brief
    case inventory(InventoryPage)
    case receipt(ReceiptPage)
}
struct SharedSheet:Identifiable {
    let id=UUID()
    let kind:SheetKind
    let version:SharedReport.Revision
}
@MainActor final class SharedSession:ObservableObject {
    let model:Workspace
    let profile:DeviceProfile?
    @Published private(set) var report:SharedReport?
    @Published private(set) var working=false
    @Published private(set) var saving=false
    @Published private(set) var needsReload=false
    @Published private(set) var lastCheck:Date?
    private var lastAttempt:Date?
    private var lastReport:Date?
    @Published var scenarioTab=0
    @Published var page:SharedPage = .home
    @Published var unit="EUR"
    @Published var month=""
    @Published var filter:FlowFilter = .all
    @Published var account:String=""
    @Published var search=""
    @Published var category=""
    @Published var entryMonth=""
    @Published var sheet:SharedSheet?
    @Published var library:ReceiptLibrary?
    @Published var access:AgentControl?
    @Published var accessSheet:AccessSheet?
    @Published var accessSection:AccessSection = .access
    @Published var issue:String?
    @Published var note:String?
    @Published var parallel=false
    @Published var active=true
    private var client:SharedAPI?
    private var work:Task<Void,Never>?
    private var ticks:Task<Void,Never>?
    private var generation=UUID()
    var companion:Bool { model.companion }
    var hidden:Bool { !active && !parallel && report != nil }
    var allowed:Bool { !working && !needsReload && !companion && report != nil }
    var expires:Date? { client?.deadline }
    var locked:Bool { report==nil }
    init(model:Workspace,profile:DeviceProfile?){
        self.model=model;self.profile=profile
        if profile==nil { issue=konturText("Der Gerätezugang ist auf diesem Mac nicht verfügbar. Das Web bleibt erreichbar.") }
        if companion {page = .agents}
    }
    func openWeb(_ section:String=""){
        guard ["","chatgpt","agents","rules","settings","journal","accounts","planning","documents","files","sources","health","audit","extensions"].contains(section),
              let profile,(try? profile.target.validatedURL()) != nil,
              let url=URL(string:profile.target.web+(section.isEmpty ? "":"#"+section)) else{return}
        let config=NSWorkspace.OpenConfiguration()
        if let browser=NSWorkspace.shared.urlForApplication(withBundleIdentifier:"com.apple.Safari"){
            NSWorkspace.shared.open([url],withApplicationAt:browser,configuration:config)
        }else{NSWorkspace.shared.open(url)}
    }
    func select(_ view:SharedPage){
        if view == .documents && companion{return}
        if view == .entries{browse();return}
        page=view
    }
    func browse(_ status:FlowFilter = .all,account id:String="",category name:String="",inMonth period:String=""){
        filter=status;account=id;category=name;entryMonth=period;search="";page = .entries
    }
    func edit(_ kind:SheetKind){
        guard let report else{return}
        note=nil
        if !needsReload {issue=nil}
        sheet=SharedSheet(kind:kind,version:report.revision)
    }
    func selectUnit(_ iso:String){
        guard let report,unit != iso,report.units.contains(iso) else{return}
        unit=iso;month=report.month;scenarioTab=0
        account="";category="";entryMonth="";search=""
        model.displayShared(report.analysis(unit))
    }
    func install(_ value:SharedReport) {
        let fresh=report==nil
        let prior=report?.month
        if !value.units.contains(unit){unit=value.units.first ?? "EUR"}
        if fresh || month==prior || value.body.summary.currencies[unit]?.months[month]==nil{month=value.month}
        if value.account(account)==nil{account=""}
        let granted=model.active
        if value.revision != report?.revision || fresh{
            access=nil;library=nil
            model.displayShared(value.analysis(unit),preservingGoal:!fresh)
            if granted {note=konturText("Daten geändert. Eine frühere lokale Agentenfreigabe ist beendet.")}
        }
        report=value;lastCheck=Date();lastReport=lastCheck;lastAttempt=lastCheck;needsReload=false;issue=nil
        if !model.data.canCompare && scenarioTab>1 {scenarioTab=0}
    }
    func unlock(){
        guard let profile,!working,client==nil else{return}
        issue=nil;working=true
        let current=generation
        let preview=companion
        work=Task{[weak self] in
            do{
                let api=try await Task.detached(priority:.userInitiated){ try profile.unlock(preview:preview) }.value
                guard let self,self.generation==current,!Task.isCancelled else{await api.end();return}
                self.client=api
                self.working=false
                self.startClock()
                self.fetch(force:true)
            }catch{
                guard let self,self.generation==current else{return}
                self.working=false
                self.issue=konturText("Mac-Freigabe ausstehend. Du kannst es erneut versuchen.")
            }
        }
    }
    func lock(_ message:String?=nil){
        generation=UUID();work?.cancel();ticks?.cancel()
        if let old=client {Task{await old.end()}}
        model.displayShared(SharedReport.emptyBook())
        access=nil;accessSheet=nil;accessSection = .access;library=nil
        client=nil;report=nil;work=nil;ticks=nil;sheet=nil;lastCheck=nil;lastAttempt=nil;lastReport=nil;scenarioTab=0
        needsReload=false;working=false;saving=false;issue=message;note=nil
        account="";category="";entryMonth="";search="";filter = .all
        month="";unit="EUR";parallel=false;page=companion ? .agents:.home
    }
    func validateTime()->Bool{
        guard let api=client else{return false}
        guard api.deadline>Date(),api.deadlineClock>ContinuousClock.now else{
            lock(konturText("Sitzung beendet. Bitte erneut am Mac bestätigen."));return false
        }
        return true
    }
    func visibility(_ visible:Bool){
        active=visible
        if visible,validateTime(),Date().timeIntervalSince(lastAttempt ?? .distantPast)>2{fetch()}
    }
    func share(tools: Set<String>, minutes: Int){
        guard companion,let api=client,report != nil,validateTime(),!needsReload,!working else{return}
        model.grant(through: api.deadlineClock, tools: tools, minutes: minutes)
    }
    private func startClock(){
        ticks?.cancel()
        ticks=Task{[weak self] in
            while !Task.isCancelled{
                do{try await Task.sleep(for:.seconds(1))}catch{return}
                guard let self,self.validateTime() else{return}
                self.model.checkExpiry()
                if (self.active||self.parallel||self.model.active) && !self.working && Date().timeIntervalSince(self.lastAttempt ?? .distantPast)>=45 { self.fetch() }
            }
        }
    }
    func fetch(force:Bool=false){
        guard let api=client,validateTime(),!working else{return}
        let last=force||needsReload||Date().timeIntervalSince(lastReport ?? .distantPast)>=300 ? nil:report?.revision
        lastAttempt=Date()
        let id=generation
        working=true
        work=Task{[weak self] in
            do{
                let updated=try await api.sync(since:last)
                guard let self,id==self.generation,self.validateTime() else{return}
                self.working=false
                if let updated {
                    let changed=self.report?.revision != nil && self.report?.revision != updated.revision
                    self.install(updated)
                    if changed && self.sheet != nil {self.issue=konturText("Der gemeinsame Stand hat sich geändert. Prüfe die neuen Werte, bevor du speicherst.")}
                    else if changed && !self.companion { self.note=konturText("Änderungen aus der gemeinsamen Übersicht übernommen.") }
                }else {self.lastCheck=Date();self.lastAttempt=self.lastCheck}
            }catch{
                guard let self,id==self.generation else{return}
                self.failed(error,saving:false)
            }
        }
    }
    func save(_ change:WorkspaceChange,from view:SharedSheet){
        guard allowed,validateTime(),let api=client,sheet?.id==view.id,report?.revision==view.version else{
            issue=konturText("Diese Ansicht ist überholt. Bitte schließen und den neuen Stand prüfen.");return
        }
        let id=generation
        working=true;saving=true;issue=nil
        work=Task{[weak self] in
            do{
                let next=try await api.save(change,at:view.version)
                guard let self,self.generation==id,self.validateTime() else{return}
                self.working=false;self.saving=false;self.sheet=nil
                self.install(next);self.note=konturText("Gespeichert. Die Änderung steht auch im Web bereit.")
            }catch{
                guard let self,id==self.generation else{return}
                self.failed(error,saving:true)
            }
        }
    }
    func loadLibrary(){
        guard !companion, let api=client,let r=report,allowed,validateTime() else{return}
        let id=generation
        working=true
        work=Task{[weak self] in
            do{
                let docs=try await api.documents(for:r)
                guard let self,id==self.generation,self.validateTime() else{return}
                self.working=false
                guard self.report?.revision==docs.version else{return}
                self.library=docs;self.issue=nil
            }catch{
                guard let self,id==self.generation else{return}
                self.library=nil
                if (error as? SharedIssue) == .unavailable || (error as? SharedIssue) == .input {
                    self.working=false;self.issue=konturText("Die Belege sind gerade nicht erreichbar. Bitte erneut laden.")
                }else{self.failed(error,saving:false)}
            }
        }
    }
    func download(_ file:ReceiptLibrary.Attachment,document:String,to url:URL,from view:SharedSheet){
        guard !companion,allowed,validateTime(),let api=client,let library,sheet?.id==view.id,
              library.version==view.version,report?.revision==view.version else{return}
        let id=generation
        working=true;issue=nil
        work=Task{[weak self] in
            do {
                let data=try await api.download(library:library,document:document,file:file)
                guard let self,id==self.generation,self.validateTime() else{return}
                self.working=false
                guard self.sheet?.id==view.id,self.report?.revision==view.version else{return}
                do{
                    try ReceiptFiles.write(data,to:url)
                    self.note=konturText("Datei gesichert.");self.sheet=nil
                }catch{self.issue=konturText("Sichern fehlgeschlagen. Wähle einen neuen Dateinamen in einem privaten Ordner.")}
            }catch{
                guard let self,id==self.generation else{return}
                self.failed(error,saving:false)
            }
        }
    }
    func loadAccess(){
        guard let api=client,let r=report,allowed,validateTime() else{return}
        let id=generation
        working=true
        work=Task{[weak self] in
            do{
                let center=try await api.controls(for:r)
                guard let self,id==self.generation,self.validateTime(),self.report?.revision==center.version else{return}
                self.working=false;self.access=center;self.issue=nil
            }catch{
                guard let self,id==self.generation else{return}
                self.access=nil
                if (error as? SharedIssue) == .locked || (error as? SharedIssue) == .expired {self.failed(error,saving:false)}
                else if (error as? SharedIssue) == .conflict{
                    self.working=false;self.needsReload=true;self.issue=konturText("Die Übersicht wurde geändert. Bitte vor der Freigabe aktualisieren.")
                }else{
                    self.working=false;self.issue=konturText("Agentenverwaltung nicht erreichbar. Bestehende Freigaben bleiben unverändert.")
                }
            }
        }
    }
    func inspect(_ sample:AgentPreview)async throws->String{
        guard let api=client,let sheet=accessSheet,allowed,validateTime() else{throw SharedIssue.locked}
        let id=generation
        working=true
        defer{if id==generation{working=false}}
        let value=try await api.inspect(sample)
        guard id==generation,validateTime(),accessSheet?.id==sheet.id,report?.revision==sheet.center.version else{
            throw SharedIssue.conflict
        }
        return value
    }
    func control(_ edit:AgentEdit,at version:SharedReport.Revision){
        guard let api=client,allowed,validateTime(),report?.revision==version,access?.version==version else{
            issue=konturText("Bitte erst den gemeinsamen Stand aktualisieren.");return
        }
        let id=generation
        working=true;saving=true;issue=nil;note=nil
        work=Task{[weak self] in
            do{
                let next=try await api.save(.agents(edit),at:version)
                guard let self,self.generation==id,self.validateTime() else{return}
                self.working=false;self.saving=false;self.accessSheet=nil
                self.install(next);self.note=konturText("Änderung auf dem Mac und im Web gespeichert.")
                self.loadAccess()
            }catch{
                guard let self,id==self.generation else{return}
                self.failed(error,saving:true)
                if (error as? SharedIssue) == .input{
                    self.issue=konturText("Freigabe abgelehnt. Name, Laufzeit, Schlüssel und Auswahl prüfen.")
                }
            }
        }
    }
    private func failed(_ error:Error,saving:Bool){
        working=false;self.saving=false;note=nil
        switch error as? SharedIssue {
        case .locked,.expired:lock(konturText("Der Zugriff ist abgelaufen oder wurde entzogen. Bitte den Gerätestatus im Web prüfen."))
        case .input where saving: issue=konturText("Die Eingabe wurde abgelehnt. Prüfe Bezeichnung, Betrag, Datum und bestehende Zuordnungen.")
        case .inconsistent:lock(konturText("Der Abgleich der Daten ist fehlgeschlagen. Öffne die Webansicht zur Prüfung."))
        default:
            if report==nil{lock(konturText("Der gemeinsame Stand ist gerade nicht erreichbar. Bitte erneut öffnen."));return}
            model.revoke()
            needsReload=true
            lastAttempt=Date()
            if error as? SharedIssue == .conflict{
                issue=konturText("Anderer Datenstand oder Abruf aktiv. Bitte aktualisieren und die Änderung erneut prüfen.")
            }else{
                issue=saving ? konturText("Speicherung unbestätigt. Erst aktualisieren und prüfen. Die Eingabe wird nicht erneut gesendet.") :
                   konturText("Verbindung unterbrochen. Die letzte bestätigte Ansicht bleibt bis zur Aktualisierung schreibgeschützt.")
            }
        }
    }
}
