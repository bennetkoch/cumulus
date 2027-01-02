import AppKit
import SwiftUI
import KonturCore

struct SharedWindow:View {
    @Environment(\.konturPalette) private var skin
    @ObservedObject var s:SharedSession
    @ObservedObject var model:Workspace
    @State private var reviewAfterUnlock = false
    var body:some View {
        ZStack{
            skin.desktopCanvas.ignoresSafeArea().allowsHitTesting(false)
            if let r=s.report {
                content(r).opacity(s.hidden ? 0:1).accessibilityHidden(s.hidden).allowsHitTesting(!s.hidden)
                if s.hidden { PrivacyPlate() }
            } else {locked}
        }
        .frame(minWidth:935,minHeight:620)
        .sheet(item:$s.sheet){ sheet in
            if let r=s.report{
                ZStack{
                    SharedEditor(report:r,request:sheet).opacity(s.hidden ? 0:1)
                        .accessibilityHidden(s.hidden).allowsHitTesting(!s.hidden)
                    if s.hidden { PrivacyPlate() }
                }.environmentObject(s).environmentObject(model).interactiveDismissDisabled(s.saving)
                  .konturAppearance()
            }
        }
        .sheet(item:$s.accessSheet){ edit in
            ZStack{
                AgentSheet(request:edit).opacity(s.hidden ? 0:1).accessibilityHidden(s.hidden).allowsHitTesting(!s.hidden)
                if s.hidden {PrivacyPlate()}
            }.environmentObject(s).environmentObject(model).interactiveDismissDisabled(true).konturAppearance()
        }
        .sheet(isPresented:$model.showDevices,onDismiss:{model.secureDevices()}) {
            OwnerDevices(session:s, parent:model).konturAppearance()
        }
        .onChange(of:s.locked) { _,isLocked in
            defer { reviewAfterUnlock = false }
            if isLocked { model.secureDevices() }
            else if reviewAfterUnlock && !s.companion && !s.hidden && s.validateTime() {
                model.openDevices(at: .sources)
            }
        }
        .onChange(of:s.issue) { _,issue in if issue != nil { reviewAfterUnlock = false } }
        .environmentObject(s).environmentObject(model).font(.system(size:14)).foregroundStyle(skin.text)
        .tint(skin.accent).environment(\.locale,KonturLanguage.locale)
    }
    private var locked:some View {
        VStack(spacing:0){
            HStack(spacing:9){ ContourMark().frame(width: 38, height: 38)
                Text("Cumulus").font(.system(size:22,weight:.semibold)).tracking(-0.9)
                Spacer()
                KonturLanguageSwitch()
                if !s.companion {
                    CumulusGuideButton(.existing, prominent: true)
                    MacDeviceButton(model:model,withTitle:true)
                }
                if s.profile != nil { Action(konturText("Web öffnen"),"safari",.outline){s.openWeb()} }
            }.padding(.leading,94).padding(.trailing,32).frame(height:70).background(skin.canvas.opacity(0.4))
            Rule()
            Spacer()
            HStack(spacing:36){
                VStack(alignment:.leading,spacing:16){
                    Image(systemName:"lock").font(.system(size:22,weight:.medium)).foregroundStyle(skin.accent)
                    Text(s.companion ? konturText("Agentenzugriff") : konturText("Deine Finanzen"))
                        .font(.system(size:46,weight:.semibold)).tracking(-1.9)
                    Text(s.companion ? konturText("Öffne die Leseansicht und entscheide dann, ob dein lokaler Agent Summen sehen darf.") :
                        konturText("Mac und Web nutzen dieselben Konten. Mit der Mac-Freigabe öffnest du deine Übersicht für 15 Minuten."))
                        .lineSpacing(4).foregroundStyle(skin.quiet).fixedSize(horizontal:false,vertical:true)
                    if let issue=s.issue{Text(issue).foregroundStyle(skin.signal).fixedSize(horizontal:false,vertical:true)}
                    HStack(spacing:15){
                        Action(s.working ? konturText("Wird geöffnet …") : konturText("Entsperren"),"lock.open",.solid){reviewAfterUnlock = false; s.unlock()}
                            .disabled(s.working||s.profile==nil).keyboardShortcut(.defaultAction)
                        if s.working{ProgressView().controlSize(.small)}
                    }.padding(.top,10)
                    if !s.companion && s.profile != nil {
                        Button {
                            reviewAfterUnlock = true
                            s.unlock()
                        } label: {
                            Label(cm("Review private import", "Privatbericht übernehmen"),
                                  systemImage: "arrow.down.doc")
                                .font(.body.weight(.medium)).frame(minHeight: 34)
                        }.buttonStyle(.plain).foregroundStyle(skin.accent).disabled(s.working)
                            .accessibilityIdentifier("review-private-import")
                            .help(cm("Unlock and preview the transfer. Nothing is copied until you confirm.",
                                     "Entsperren und Übernahme prüfen. Kopiert wird erst nach Bestätigung."))
                    }
                }.frame(width:369,alignment:.leading)
                HomeCards().frame(width:385,height:307)
            }.padding(.horizontal,40)
            Spacer()
            if let p=s.profile {
                Text(konturText("Gerät  ·  ")+String(p.fingerprint.prefix(12))).muted(12).padding(.bottom,18)
            }
        }
    }
    private func content(_ r:SharedReport)->some View{
        VStack(spacing:0){
            header
            Rule()
            ScrollView{
                VStack(alignment:.leading,spacing:22){
                    HStack(spacing:14){
                        if s.page != .home{Text(konturText(s.page.rawValue)).pageTitle()}
                        else{
                            Label(s.profile == nil ? konturText("Gemeinsame Übersicht · Beispieldaten") : s.companion ? konturText("Private Leseansicht") : konturText("Gemeinsame Übersicht"),systemImage:s.companion ? "eye":"checkmark.shield")
                                .muted(13)
                        }
                        Spacer()
                        if s.working { ProgressView().controlSize(.small) }
                        if let checked=s.lastCheck {
                            HStack(spacing:5){
                                Circle().fill(s.needsReload ? skin.signal : skin.accent).frame(width:6,height:6)
                                Text(s.needsReload ? konturText("Letzter Stand"):konturText("Abgeglichen"))
                                Text(checked,style:.time)
                            }.muted(12).help(konturText("Zuletzt mit dem gemeinsamen Datenstand verglichen. Den Bankabruf siehst du unter Konten."))
                        }
                        if s.page == .home{
                            Picker(konturText("Monat"),selection:$s.month){
                                ForEach(months(r),id:\.self){id in Text(model.month(id,year:true,long:true)).tag(id)}
                            }.labelsHidden().frame(width:148)
                        }
                        if r.units.count>1 && s.page != .agents && s.page != .documents {
                            Picker(konturText("Währung"),selection:Binding(get:{s.unit},set:{s.selectUnit($0)})){
                                ForEach(r.units,id:\.self){Text($0).tag($0)}
                            }.labelsHidden().frame(width:75)
                        }
                    }
                    if let txt=s.issue ?? s.note {
                        HStack(spacing:10){
                            Image(systemName:s.issue==nil ? "checkmark.circle":"exclamationmark.triangle")
                            Text(txt).fixedSize(horizontal:false,vertical:true);Spacer()
                            if s.needsReload {Action(konturText("Aktualisieren"),"arrow.clockwise",.outline){s.fetch(force:true)}.disabled(s.working)}
                            else{Action("","xmark",.normal){s.note=nil;s.issue=nil}.accessibilityLabel(konturText("Hinweis schließen"))}
                        }.foregroundStyle(s.issue==nil ? skin.accent:skin.signal).padding(.horizontal,14).padding(.vertical,6).card(skin.wash)
                    }
                    switch s.page {
                    case .home:SharedHome(r:r)
                    case .entries:SharedJournal(r:r)
                    case .accounts:SharedAccounts(r:r)
                    case .documents:if !s.companion { ReceiptShelf(report:r) }
                    case .plan, .model:
                        if !s.companion { boardAccess }
                    case .agents:
                        if s.companion {
                            SharedAgentPanel(r:r)
                        } else {
                            boardAccess
                            AgentCenter(r:r)
                        }
                    }
                }.frame(maxWidth:1160).padding(.horizontal,40).padding(.vertical,22).frame(maxWidth:.infinity,alignment:.leading)
            }.id(s.page)
        }
    }
    private func months(_ r:SharedReport)->[String] {
        (r.body.summary.currencies[s.unit]?.months.keys.map{$0} ?? []).sorted(by:>)
    }
    private var boardAccess: some View {
        HStack(spacing: 24) {
            VStack(alignment: .leading, spacing: 13) {
                Text(cm("Your agent dashboards", "Deine Agenten-Dashboards")).font(.title2.bold())
                Text(cm("Use the encrypted copy on your devices for plans and progress. To start from this report, review the transfer there. Direct access to the original report stays read-only.",
                       "Nutze die verschlüsselte Kopie auf deinen Geräten für Pläne und Fortschritt. Um mit diesem Bericht zu starten, prüfe dort die Übernahme. Der direkte Agentenzugriff auf den ursprünglichen Bericht bleibt lesend."))
                    .foregroundStyle(skin.quiet).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Action(cm("Open dashboards", "Dashboards öffnen"), "square.grid.2x2", .solid) {
                        model.openDevices(at: .lab)
                    }
                    Action(cm("Connect an agent", "Agent verbinden"), "arrow.up.right", .outline) {
                        model.openDevices(at: .agents)
                    }
                }
            }
            HomeCards().frame(width: 247, height: 185).accessibilityHidden(true)
        }.padding(23).card(skin.tile).disabled(s.working || s.saving)
    }
    private var header:some View{
        HStack(spacing:4){
            Button{ s.select(.home) }label:{
                HStack(spacing:8){ContourMark().frame(width: 38, height: 38)
                    Text("Cumulus").font(.system(size:21,weight:.semibold)).tracking(-0.9)}
            }.buttonStyle(.plain).accessibilityLabel(konturText("Cumulus · Start"))
            Spacer(minLength:6)
            ViewThatFits(in:.horizontal){
                HStack(spacing:4){ForEach(SharedPage.allCases.filter{$0 != .model && (!s.companion || ($0 != .documents && $0 != .plan))}){id in SharedTab(tab:id)}}.fixedSize()
                HStack(spacing:6){ForEach(SharedPage.allCases.filter{$0 != .model && (!s.companion || ($0 != .documents && $0 != .plan))}){id in SharedTab(tab:id,compact:true)}}
            }
            Spacer(minLength:6)
            HStack(spacing:5){
                KonturLanguageSwitch().padding(.trailing, 5)
                if !s.companion {
                    CumulusGuideButton(.existing, routes: [.files, .agents, .boards, .sync, .month]) { route in
                        guard s.allowed, !s.hidden, !s.working, !s.saving, !s.locked, s.sheet == nil else { return }
                        switch route {
                        case .files: model.openDevices(at: .sources)
                        case .agents: model.openDevices(at: .agents)
                        case .boards: model.openDevices(at: .lab)
                        case .month: model.openDevices(at: .progress)
                        case .sync: model.openDevices(sync: true)
                        default: break
                        }
                    }.disabled(s.saving || s.working)
                    MacDeviceButton(model:model).disabled(s.saving || s.working)
                }
                Action("","arrow.clockwise",.normal){s.fetch(force:true)}.help(konturText("Jetzt abgleichen")).disabled(s.working).accessibilityLabel(konturText("Abgleichen"))
                Action("","lock",.normal){s.lock()}.help(konturText("Sperren")).accessibilityLabel(konturText("Sperren")).disabled(s.saving)
                Action("","gearshape",.normal){s.edit(.appearance)}.help(konturText("Einstellungen")).accessibilityLabel(konturText("Einstellungen"))
            }
        }.padding(.leading,93).padding(.trailing,22).frame(height:69).background(skin.canvas.opacity(skin.choice.contrast ? 1 : 0.40))
    }
}
struct PrivacyPlate:View{
    @Environment(\.konturPalette) var skin
    var body:some View{
        VStack(spacing:14){
            ContourMark().frame(width:46,height:46)
            Label(konturText("Finanzen ausgeblendet"),systemImage:"eye.slash").subheading()
            Text(konturText("Zum Anzeigen ins Fenster klicken.")).muted()
        }.frame(maxWidth:.infinity,maxHeight:.infinity).background(skin.canvas)
    }
}
private struct SharedTab:View{
    @Environment(\.konturPalette) var skin
    @EnvironmentObject var s:SharedSession
    @State var over=false
    let tab:SharedPage
    var compact=false
    var body:some View{
        Button { s.select(tab) } label:{
            HStack(spacing:6){
                Image(systemName:tab.icon).font(.system(size:12))
                if !compact || tab==s.page {Text(konturText(tab.rawValue)).lineLimit(1).minimumScaleFactor(0.85)}
            }.font(.system(size:13,weight:.medium)).padding(.horizontal,7).frame(height:37)
                .foregroundStyle(tab==s.page || over ? skin.text:skin.quiet)
                .background(skin.text.opacity(tab==s.page ? 0.095 : over ? 0.04 : 0),in:Capsule())
                .overlay{if tab==s.page {Capsule().strokeBorder(skin.edge.opacity(0.46),lineWidth:1)}}
                .contentShape(Capsule())
        }.buttonStyle(.plain).onHover{over=$0}.help(konturText(tab.rawValue)).accessibilityLabel(konturText(tab.rawValue)).accessibilityAddTraits(tab==s.page ? .isSelected:[])
    }
}
