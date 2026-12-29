import AppKit
import SwiftUI
import KonturCore

enum AccessSection:String,CaseIterable,Identifiable {
    case access="Zugriff",sources="Quellen",rules="Regeln",health="Prüfung",history="Protokoll",tools="Werkzeuge",local="Weitere"
    var id:String{rawValue}
}
struct AccessSheet:Identifiable{
    enum Mode {case profile(AgentControl.Profile?),test(AgentControl.Profile),rule(Int)}
    let id=UUID()
    let center:AgentControl
    let mode:Mode
}

struct AgentCenter:View{
    @EnvironmentObject var s:SharedSession
    @EnvironmentObject var m:Workspace
    @Environment(\.konturPalette) private var skin
    let r:SharedReport
    @State private var proposal:Approval?
    @State private var onlyIssues=true
    @State private var eventFilter=""
    private struct Approval:Identifiable {
        let id=UUID()
        let change:AgentEdit
        let version:SharedReport.Revision
        let title,reason:String
    }
    private let state=["active":konturText("Aktiv"),"disabled":konturText("Gesperrt"),"expired":konturText("Abgelaufen"),"paused":konturText("Pausiert"),"changed":konturText("Zuordnung prüfen")]
    private var waiting:Bool {s.needsReload || s.working}
    var body:some View{
        VStack(alignment:.leading,spacing:22){
            HStack(spacing:15){
                Picker(konturText("Bereich"),selection:$s.accessSection){
                    ForEach(AccessSection.allCases){section in Text(konturText(section.rawValue)).tag(section)}
                }.pickerStyle(.segmented).labelsHidden().controlSize(.large)
                Action("","arrow.clockwise",.outline){s.loadAccess()}.help(konturText("Freigaben und Protokoll aktualisieren"))
                    .disabled(waiting).accessibilityLabel(konturText("Zugriffe aktualisieren"))
            }
            if s.accessSection == .local{ SharedAgentPanel(r:r) }
            else if let c=s.access,c.version==r.revision {
                Group{
                    switch s.accessSection{
                    case .access: profiles(c)
                    case .sources: sources(c)
                    case .rules: rules(c)
                    case .health: quality(c)
                    case .history: history(c)
                    case .tools: tools(c)
                    case .local:EmptyView()
                    }
                }.disabled(waiting)
            }else if s.working{ProgressView(konturText("Freigaben laden …")).frame(maxWidth:.infinity,minHeight:200)}
            else {
                VStack(alignment:.leading,spacing:14){
                    Text(konturText("Agentenzugriff")).subheading()
                    Text(konturText("Öffne den gemeinsamen Stand, um Profile, Datenquellen und Zugriffe zu prüfen.")).muted()
                    HStack{
                        Action(konturText("Stand laden"),"arrow.clockwise",.solid){if s.needsReload{s.fetch(force:true)}else{s.loadAccess()}}
                        Action(konturText("Im Web öffnen"),"safari",.outline){s.openWeb("agents")}
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(22).card()
            }
        }
        .onAppear{if s.access==nil{s.loadAccess()}}
        .onChange(of:r.revision){if s.access==nil && !s.working{s.loadAccess()}}
        .onChange(of:s.working){_,w in
            if !w,s.access==nil,s.issue==nil,s.accessSheet==nil,!s.needsReload{s.loadAccess()}
        }
        .alert(proposal?.title ?? konturText("Änderung"),isPresented:Binding(get:{proposal != nil},set:{if !$0{proposal=nil}}),presenting:proposal){p in
            Button(konturText("Abbrechen"),role:.cancel){}
            Button(konturText("Bestätigen")){s.control(p.change,at:p.version)}
        }message:{p in Text(p.reason)}
    }
    private func confirm(_ c:AgentControl,_ edit:AgentEdit,_ title:String,_ description:String=konturText("Diese Änderung gilt auf dem Mac und im Web.")){
        proposal=Approval(change:edit,version:c.version,title:title,reason:description)
    }
    private func stat(_ t:String,_ n:String)->some View {
        HStack{Text(t).muted();Spacer();Text(n).numeric(14)}
    }
    private func tag(_ t:String,_ active:Bool)->some View{
        HStack(spacing:6){Circle().frame(width:6,height:6);Text(t).font(.system(size:12,weight:.medium))}
            .foregroundStyle(active ? skin.accent:skin.signal)
    }
    private func profiles(_ c:AgentControl)->some View{
        let site=c.profiles.first{$0.id=="site"}
        let legacy = !c.hosted && c.master && !c.legacyTools.isEmpty
        let n=c.profiles.filter{$0.status=="active"}.count+(legacy ? 1:0)
        return HStack(alignment:.top,spacing:26){
            VStack(alignment:.leading,spacing:16){
                if site==nil{
                    VStack(alignment:.leading,spacing:16){
                        HStack(spacing:14){
                            HorizonGlyph(.orbit).frame(width:52,height:52)
                            VStack(alignment:.leading,spacing:4){Text("ChatGPT").subheading();Text(konturText("Gemeinsame Verbindung")).muted()}
                            Spacer()
                            tag(legacy ? konturText("Aktiv"):konturText("Gesperrt"),legacy)
                        }
                        Text(c.hosted ? konturText("Das eingeschränkte Profil wurde widerrufen. Die bisherigen Werkzeuge bleiben gesperrt.") :
                            legacy ? (KonturLanguage.english ? "Legacy access covers all accounts and \(c.legacyTools.count) tools. Create a profile to narrow the scope." : "Bisherige Freigabe für alle Konten mit \(c.legacyTools.count) Werkzeugen. Ein individuelles Profil grenzt die Auswahl ein.") :
                                konturText("Die gemeinsame Verbindung ist ausgeschaltet.")).muted(14).fixedSize(horizontal:false,vertical:true)
                        Action(konturText("Konten und Rechte wählen"),"safari",.solid){s.openWeb("chatgpt")}
                        Text(konturText("Die erste Kopplung nutzt die bestätigte ChatGPT-Identität im privaten Webzugang. Änderungen sind danach auch hier möglich.")).muted(12).fixedSize(horizontal:false,vertical:true)
                    }.frame(maxWidth:.infinity,alignment:.leading).padding(22).card()
                }
                ForEach(c.profiles){p in profile(p,c)}
                VStack(alignment:.leading,spacing:13){
                    Text(konturText("Eigener MCP-Client")).subheading()
                    Text(konturText("Ein Profil pro Verbindung. Schlüssel und Vorschau bleiben getrennt von deinem Besitzerzugang.")).muted().fixedSize(horizontal:false,vertical:true)
                    HStack{
                        Action(konturText("Client verbinden"),"plus",.solid){s.accessSheet=AccessSheet(center:c,mode:.profile(nil))}
                        Action(konturText("Per Web koppeln"),"doc.on.doc",.outline){pair()}
                    }
                    Text(konturText("Für Claude Desktop, Gemini CLI, Codex und weitere Clients mit lokalem MCP.")).muted(12)
                }.frame(maxWidth:.infinity,alignment:.leading).padding(22).card()
            }.frame(maxWidth:.infinity)
            VStack(alignment:.leading,spacing:19){
                VStack(alignment:.leading,spacing:16){
                    Text(konturText("Datenzugriff")).muted()
                    Text(n==1 ? konturText("1 aktiver Zugang"):(KonturLanguage.english ? "\(n) active connections" : "\(n) aktive Zugänge")).font(.system(size:23,weight:.medium)).tracking(-0.8)
                    stat(konturText("Konten im Bestand"),String(c.sources.count))
                    stat(konturText("Buchungen zur Prüfung"),String(c.sources.reduce(0){$0+$1.review}))
                    Rule()
                    Action(konturText("Abrufe ansehen"),"clock",.outline){s.accessSection = .history}
                }.padding(21).card(skin.wash)
                VStack(alignment:.leading,spacing:14){
                    Text("ChatGPT").subheading()
                    Text(konturText("Der Hauptschalter gilt für die gemeinsame Verbindung. Lokale Profile und separate Bestandsleser bleiben unabhängig.")).muted().fixedSize(horizontal:false,vertical:true)
                    Action(c.master ? konturText("ChatGPT sperren"):konturText("ChatGPT einschalten"),c.master ? "lock":"lock.open",.outline){
                        confirm(c,.master(!c.master),c.master ? konturText("ChatGPT sperren?"):konturText("ChatGPT einschalten?"),
                          c.master ? konturText("Alle künftigen Aufrufe dieser Verbindung werden gesperrt.") : c.hosted ? konturText("Nur das aktivierte Profil wird freigegeben.") : konturText("Die bisherigen Rechte für sämtliche Konten werden wieder aktiviert."))
                    }
                    if c.hosted && site==nil{
                        Action(konturText("Bisherigen Modus vorbereiten"),"arrow.uturn.backward",.outline){
                            confirm(c,.prepareLegacy,konturText("Profilmodus verlassen?"),konturText("Für die bisherige gemeinsame Verbindung gelten alle Konten. Sie bleibt bis zum separaten Einschalten gesperrt."))
                        }
                    }
                }.padding(21).card()
                Text(konturText("Nur Lesezugriff. Der Client kann freigegebene Daten an seinen Modellanbieter übermitteln. Zahlungen und Bankzugangsdaten sind ausgeschlossen.")).muted(12).lineSpacing(2)
            }.frame(width:300)
        }
    }
    private func pair(){
        guard let target=s.profile?.target else{return}
        let panel=NSAlert()
        panel.messageText=konturText("Öffentlichen Kopplungscode erstellen?")
        panel.informativeText=konturText("Cumulus legt auf diesem Mac einen separaten Geräteschlüssel an. Nur der öffentliche Code wird für zwei Minuten kopiert. Füge ihn im Web unter Agenten → MCP-Client verbinden ein.")
        panel.addButton(withTitle:konturText("Code kopieren"));panel.addButton(withTitle:konturText("Abbrechen"))
        guard panel.runModal() == .alertFirstButtonReturn,s.validateTime() else{return}
        do{
            let key=try ReaderIdentity.create(target:target)
            m.copy(key.pairing,tag:"pairCode",local:true)
            s.note=konturText("Öffentlichen Kopplungscode kopiert. Erst die Freigabe im Web erlaubt Zugriff.")
        }catch{s.issue=konturText("Kopplungscode konnte nicht erstellt werden.")}
    }
    private func profile(_ g:AgentControl.Profile,_ c:AgentControl)->some View{
        let local=s.profile.map{ReaderIdentity.matches(g,target:$0.target)} ?? false
        return VStack(alignment:.leading,spacing:15){
            HStack(spacing:14){
                Image(systemName:g.id=="site" ? "point.3.connected.trianglepath.dotted":"checkmark.shield")
                    .font(.system(size:23)).foregroundStyle(skin.accent).frame(width:46,height:46).card(skin.wash,r:13)
                VStack(alignment:.leading,spacing:4){
                    Text(g.name).subheading()
                    Text(g.id=="site" ? konturText("ChatGPT · gemeinsame Verbindung"):"MCP · "+String(g.fingerprint.prefix(10))).muted(12)
                }
                Spacer();tag(state[g.status] ?? konturText("Prüfen"),g.status=="active")
            }
            Text((KonturLanguage.english ? "\(g.accounts.count) accounts  ·  \(g.tools.count) tools  ·  Until " : "\(g.accounts.count) Konten  ·  \(g.tools.count) Werkzeuge  ·  Bis ")+SharedSession.date(g.until)).font(.system(size:14))
            if let ids=g.assets,!ids.isEmpty{Text((KonturLanguage.english ? "\(ids.count) separate valuations" : "\(ids.count) separate Bewertungen")).muted(12)}
            let extras=[g.names ? konturText("Namen"):nil,g.debts ? konturText("Kreditdetails"):nil,g.receipts ? konturText("Belegdaten"):nil].compactMap{$0}
            Text(extras.isEmpty ? konturText("Ohne Händlernamen, Kreditdetails und Belege"):extras.joined(separator:" · ")).muted()
            ViewThatFits(in:.horizontal){
                HStack{profileActions(g,c)}
                VStack(alignment:.leading){profileActions(g,c)}
            }
            if local{
                Rule()
                HStack{
                    config(g,false);config(g,true)
                }
                Text(konturText("Der erste Abruf erfordert eine persönliche Freigabe am Mac. Die lokale Sitzung dauert höchstens 15 Minuten.")).muted(12).fixedSize(horizontal:false,vertical:true)
            }
        }.padding(22).card()
    }
    @ViewBuilder private func profileActions(_ g:AgentControl.Profile,_ c:AgentControl)->some View{
        if g.status=="active"{
            Action(konturText("Ansicht testen"),"eye",.outline){s.accessSheet=AccessSheet(center:c,mode:.test(g))}
        }
        Action(konturText("Bearbeiten"),"slider.horizontal.3",.outline){s.accessSheet=AccessSheet(center:c,mode:.profile(g))}
        if g.status=="active" || g.status=="paused"{
            Action(g.active ? konturText("Pausieren"):konturText("Fortsetzen"),nil,.outline){
                confirm(c,g.active ? .pause(g.id):.resume(g.id),g.active ? konturText("Zugriff pausieren?"):konturText("Zugriff wieder freigeben?"))
            }
        }
        Action(konturText("Widerrufen"),nil,.normal){
            confirm(c,.revoke(g.id),konturText("Zugriff widerrufen?"),(KonturLanguage.english ? "“" : "„")+g.name+konturText("“ kann danach keine neuen Daten lesen. Bereits gelesene Daten können beim Anbieter gespeichert sein."))
        }
    }
    private func config(_ g:AgentControl.Profile,_ toml:Bool)->some View{
        let id=g.id+(toml ? "-toml":"-json")
        return Action(m.copyID==id ? konturText("Kopiert"):toml ? "Codex · TOML":"MCP · JSON","doc.on.doc",.outline){
            guard let path=Bundle.main.executableURL?.path,
                  let text=try? ReaderIdentity.configuration(id:g.id,executable:path,toml:toml) else{return}
            m.copy(text,tag:id,local:true)
            s.note=konturText("Konfiguration lokal kopiert. Im MCP-Client als eigenen Server ergänzen.")
        }
    }
    private func interval(_ key:String,_ hours:Int,_ c:AgentControl)->some View{
        let options=key=="$mail" ? [24,48,72,0]:[6,12,24,0]
        return Picker(konturText("Abruf"),selection:Binding(get:{hours},set:{n in
            if n != hours{confirm(c,.interval(key,n),n==0 ? konturText("Abruf pausieren?"):(KonturLanguage.english ? "Sync every \(n) hours?" : "Alle \(n) Stunden abrufen?"),
                konturText("Die Bankfreigabe und vorhandene Daten bleiben erhalten. Banklimits haben Vorrang."))}
        })){
            ForEach(options,id:\.self){n in Text(n==0 ? konturText("Pausiert"):(KonturLanguage.english ? "Every \(n) hr" : "Alle \(n) Std.")).tag(n)}
        }.labelsHidden().frame(width:136)
    }
    private func source(_ a:AgentControl.Source)->some View{
        let item=r.account(a.account)
        return HStack(spacing:12){
            BankEmblem(item:item,size:37)
            VStack(alignment:.leading,spacing:4){
                Text(item?.title ?? a.account).fontWeight(.medium)
                Text([a.account,a.currency,a.linked ? SharedSession.time(a.checked):konturText("Manuell oder Auszug")].joined(separator:" · ")).muted(12)
            }
        }
    }
    private func sources(_ c:AgentControl)->some View{
        HStack(alignment:.top,spacing:24){
            VStack(alignment:.leading,spacing:16){
                Text(konturText("Konten & Abrufe")).subheading()
                Text(konturText("Der gemeinsame Zeitplan prüft alle sechs Stunden fällige Quellen.")).muted()
                ForEach(c.sources){a in
                    Rule()
                    HStack{
                        source(a);Spacer(minLength:10)
                        if a.linked,let n=a.frequency{interval(a.id,n,c)}
                        else{Text((KonturLanguage.english ? "\(a.rows) entries" : "\(a.rows) Einträge")).muted()}
                        Action("","arrow.right",.outline){s.browse(.all,account:a.account)}.accessibilityLabel(konturText("Buchungen öffnen"))
                    }
                }
            }.frame(maxWidth:.infinity,alignment:.leading).padding(22).card()
            VStack(alignment:.leading,spacing:15){
                ForEach(c.auxiliary){a in
                    VStack(alignment:.leading,spacing:12){
                        Text(a.id=="$mail" ? "iCloud Mail":konturText("PayPal-Abgleich")).subheading()
                        Text(a.id=="$mail" ? konturText("Kartenabrechnungen aus dem freigegebenen Postfach."):konturText("Zusatzdaten für gebuchte Umsätze.")).muted()
                        tag(!a.enabled ? konturText("Aus"):a.frequency==0 ? konturText("Pausiert"):a.issue ? konturText("Prüfen"):konturText("Aktiv"),a.enabled && !a.issue && a.frequency>0)
                        if a.checked != nil{Text(konturText("Letzter Abruf · ")+SharedSession.time(a.checked)).muted(12)}
                        if a.enabled{interval(a.id,a.frequency,c)}
                        Action(konturText("Im Web einrichten"),"safari",.outline){s.openWeb("files")}
                    }.frame(maxWidth:.infinity,alignment:.leading).padding(20).card()
                }
                Action(konturText("Weitere Quellen"),"plus",.outline){s.openWeb("sources")}
                Action(konturText("Belege verwalten"),"doc",.outline){s.openWeb("documents")}
                Action(konturText("Namen und Anlagen"),"slider.horizontal.3",.outline){s.openWeb("settings")}
            }.frame(width:285)
        }
    }
    private func ruleLabel(_ rule:AgentControl.Rule)->String{
        let pattern=rule.exact ?? rule.contains ?? ""
        let mode=rule.exact==nil ? konturText("Enthält"):konturText("Genau")
        let who=rule.account ?? konturText("Alle Konten")
        var text="\(mode) „\(pattern)“ · \(who)"
        if let low=rule.min_amount {text+=konturText(" · ab ")+KonturLanguage.decimal(low)}
        if let high=rule.max_amount {text+=konturText(" · bis ")+KonturLanguage.decimal(high)}
        return text
    }
    private func rules(_ c:AgentControl)->some View{
        VStack(alignment:.leading,spacing:19){
            HStack(spacing:22){
                VStack(alignment:.leading,spacing:7){
                    Text(konturText("Automatische Zuordnung")).subheading()
                    Text(c.processing.paused ? konturText("Pausiert. Manuelle Zuordnungen bleiben erhalten."):konturText("Aktiv. Eindeutige Fälle werden im gemeinsamen Bestand zugeordnet.")).muted()
                }
                Spacer()
                Action(c.processing.paused ? konturText("Fortsetzen"):konturText("Pausieren"),c.processing.paused ? "play":"pause",.outline){
                    confirm(c,.automatic(c.processing.paused),c.processing.paused ? konturText("Zuordnung fortsetzen?"):konturText("Zuordnung pausieren?"))
                }
            }.padding(22).card(skin.wash)
            VStack(alignment:.leading,spacing:14){
                HStack{Text(konturText("Kategorieregeln")).subheading();Spacer()
                    Action(konturText("Regel hinzufügen"),"plus",.solid){s.accessSheet=AccessSheet(center:c,mode:.rule(-1))}}
                Text(konturText("Die erste zutreffende Regel gewinnt. Deine manuelle Kategorie hat Vorrang. Regeln bestätigen keine offenen Umsätze.")).muted()
                ForEach(c.processing.rules.indices,id:\.self){i in
                    let rule=c.processing.rules[i]
                    Rule()
                    HStack(spacing:10){
                        Text("\(i+1)").muted().frame(width:25)
                        VStack(alignment:.leading,spacing:4){
                            Text(rule.category).fontWeight(.medium)
                            Text(ruleLabel(rule)).muted()
                        }
                        Spacer()
                        Action("","arrow.up",.outline){confirm(c,.moveRule(i,i-1),konturText("Regel nach oben verschieben?"))}.disabled(i==0).accessibilityLabel(konturText("Höher"))
                        Action("","arrow.down",.outline){confirm(c,.moveRule(i,i+1),konturText("Regel nach unten verschieben?"))}.disabled(i==c.processing.rules.count-1).accessibilityLabel(konturText("Tiefer"))
                        Action(konturText("Bearbeiten"),"pencil",.outline){s.accessSheet=AccessSheet(center:c,mode:.rule(i))}
                        Action("","trash",.normal){confirm(c,.removeRule(i),konturText("Regel entfernen?"))}.accessibilityLabel(konturText("Regel entfernen"))
                    }
                }
                if c.processing.rules.isEmpty{Text(konturText("Noch keine eigenen Regeln.")).muted()}
            }.padding(22).card()
            Action(konturText("Termine und Abos im Web"),"safari",.outline){s.openWeb("planning")}
        }
    }
    private func reasons(_ a:AgentControl.Source)->String{
        let names=["paused":konturText("Abruf pausiert"),"expired":konturText("Freigabe abgelaufen"),"stale":konturText("Abruf veraltet"),"direction":konturText("Richtung fehlt"),"gap":konturText("Buchung fehlt"),
            "duplicate":konturText("Mögliche Dublette"),"unconfirmed":konturText("Buchsaldo offen"),"discrepancy":konturText("Salden weichen ab"),"balance_stale":konturText("Saldo veraltet"),
            "newer_bookings":konturText("Neuere Buchungen"),"provider_error":konturText("Abruf fehlgeschlagen"),"incomplete":konturText("Verlauf unvollständig"),"currency":konturText("Währung offen"),
            "reconnect":konturText("Kein aktiver Abruf"),"available_only":konturText("Nur verfügbar"),"empty":konturText("Kein Saldo"),"undated":konturText("Stichtag fehlt"),
            "unsupported":konturText("Unklarer Saldotyp"),"forbidden":konturText("Saldo nicht freigegeben"),"other_currency":konturText("Andere Währung"),"future":konturText("Salden in der Zukunft"),"ambiguous":konturText("Mehrere Salden")]
        return a.flags.map{names[$0] ?? konturText("Quelle prüfen")}.joined(separator:" · ")
    }
    private func quality(_ c:AgentControl)->some View{
        let items=c.sources.filter{!onlyIssues || $0.needsReview}
        return VStack(alignment:.leading,spacing:16){
            HStack{
                Text(konturText("Datenqualität")).subheading();Spacer()
                Toggle(konturText("Nur mit Hinweisen"),isOn:$onlyIssues).toggleStyle(.switch)
            }
            Text(konturText("Buchsaldo und verfügbarer Betrag bleiben getrennt. Eine vollständige Seite bestätigt nur das abgerufene Zeitfenster.")).muted(14)
            if items.isEmpty{Text(konturText("Keine Hinweise für diese Auswahl.")).muted()}
            ForEach(items){a in
                Rule()
                HStack{
                    VStack(alignment:.leading,spacing:7){
                        source(a)
                        if !a.flags.isEmpty{Text(reasons(a)).font(.system(size:13)).foregroundStyle(skin.signal)}
                        Text((KonturLanguage.english ? "\(a.rows) entries · \(a.pending) pending · \(a.review) to review" : "\(a.rows) Einträge · \(a.pending) vorgemerkt · \(a.review) prüfen")).muted(12)
                    }
                    Spacer()
                    if a.review>0{
                        Action(konturText("Prüfen"),"list.bullet",.solid){
                            if r.units.contains(a.currency){s.selectUnit(a.currency)}
                            s.browse(.review,account:a.account)
                        }
                    }
                    Action(konturText("Abgleich"),"safari",.outline){s.openWeb("health")}
                }
            }
            Rule()
            HStack{
                Text((KonturLanguage.english ? "\(c.processing.conflicts) matching conflicts · \(c.processing.receipts) receipts with conflicts" : "\(c.processing.conflicts) Zuordnungskonflikte · \(c.processing.receipts) Belege mit Konflikten")).muted()
                Spacer();Action(konturText("Belege öffnen"),"safari",.outline){s.openWeb("documents")}
            }
        }.padding(22).card()
    }
    private func history(_ c:AgentControl)->some View{
        let items=c.activity.filter{eventFilter.isEmpty || ($0.id ?? "removed")==eventFilter}
        return VStack(alignment:.leading,spacing:16){
            HStack{
                Text(konturText("Letzte Abrufe")).subheading();Spacer()
                Picker(konturText("Profil"),selection:$eventFilter){
                    Text(konturText("Alle Profile")).tag("")
                    ForEach(c.profiles){p in Text(p.name).tag(p.id)}
                    Text(konturText("Widerrufen")).tag("removed")
                }.labelsHidden().frame(width:196)
            }
            Text(konturText("Bis zu 80 aktuelle Anfragen aus 30 Tagen. Nur die neuen Profile. Ohne Beträge, Parameter und Antworten.")).muted(14)
            if items.isEmpty{Text(konturText("Keine Abrufe in dieser Auswahl.")).muted()}
            ForEach(items.indices,id:\.self){i in
                let e=items[i]
                Rule()
                HStack{
                    Text(SharedSession.time(e.at)).muted().frame(width:148,alignment:.leading)
                    Text(c.profiles.first{$0.id==e.id}?.name ?? konturText("Widerrufen")).frame(width:180,alignment:.leading)
                    Text(c.catalog.first{$0.name==e.operation} .map { konturText($0.title) } ?? (e.operation=="tools/list" ? konturText("Werkzeugliste"):konturText("Unbekannte Anfrage")))
                    Spacer()
                    tag(e.allowed ? konturText("Freigegeben"):konturText("Abgelehnt"),e.allowed)
                }
            }
        }.padding(22).card()
    }
    private func tools(_ c:AgentControl)->some View{
        VStack(alignment:.leading,spacing:16){
            Text(konturText("Werkzeugkatalog")).subheading()
            Text(konturText("Der Agent sieht nur die ausgewählten Werkzeuge. Beträge sind ganze Cent je Währung. Eine Simulation ändert den Datenbestand nicht.")).muted(14)
            ForEach(c.catalog){t in
                Rule()
                HStack{
                    Text(konturText(t.title)).fontWeight(.medium).frame(width:220,alignment:.leading)
                    Text(t.name).font(.system(size:13,design:.monospaced)).foregroundStyle(skin.accent)
                    Spacer()
                    let count=c.profiles.filter{$0.status=="active" && $0.tools.contains(t.name)}.count
                    Text(count==1 ? konturText("1 Profil"):(KonturLanguage.english ? "\(count) profiles" : "\(count) Profile")).muted()
                }
            }
        }.padding(22).card()
    }
}
