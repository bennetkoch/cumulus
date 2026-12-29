import SwiftUI
import KonturCore

struct SharedScenarios:View {
    @EnvironmentObject var s:SharedSession
    @EnvironmentObject var m:Workspace
    @Environment(\.konturPalette) var skin
    @State var selection=""
    @State var count=2
    @State var cost="0"
    var tab:Int { s.scenarioTab }
    let r:SharedReport
    var options:[Handoff.Experiment]{r.verified.experiments.filter{$0.unit==s.unit}.sorted{$0.net>$1.net}}
    var body:some View{
        VStack(alignment:.leading,spacing:20){
            Picker(konturText("Modell"),selection:$s.scenarioTab){
                Text(konturText("Käufe ersetzen")).tag(0)
                Text(konturText("Monatslimits")).tag(1)
                if m.data.canCompare{Text(konturText("Gewohnheit")).tag(2);Text(konturText("Kombination")).tag(3)}
            }.labelsHidden().pickerStyle(.segmented).frame(maxWidth:510)
            if tab != 0 && m.data.canCompare{
                HStack(spacing:14){
                    Text(konturText("Sparziel pro Monat")).muted()
                    Text(s.money(m.goal.target)).numeric(19)
                    Spacer()
                    Action(konturText("Ziel ändern"),"pencil",.outline){s.edit(.target)}
                    Action(konturText("Prioritäten"),"lock",.outline){s.edit(.priorities)}
                }
                Text(konturText("Annahmen für diese Sitzung · Budgets und Sparziele in der Planung bleiben unverändert.")).muted(12)
                Rule()
            }
            if tab==0{ observed } else if tab==2 && m.data.canCompare{HabitView()}
            else if tab==3 && m.data.canCompare{RoutineView()}
            else{ forecast }
        }.onChange(of:s.unit){_,_ in selection="";count=2;s.scenarioTab=0;cost="0"}
         .onChange(of:m.panel){_,next in
             if next == .priorities {m.panel=nil;s.edit(.priorities)}
         }
    }
    @ViewBuilder private var observed:some View{
        if let item=options.first(where:{$0.id==selection}) ?? options.first{
            HStack(alignment:.top,spacing:32){
                VStack(alignment:.leading,spacing:17){
                    Text(konturText("Welche Käufe kannst du ersetzen?")).subheading()
                    Text(konturText("Vergleiche die günstigsten und teuersten Käufe der Kategorie. Erstattungen und Ersatzkosten fließen in die Spanne ein.")).muted(14).lineSpacing(3)
                    ForEach(options){x in
                        Button{selection=x.id;count=2}label:{
                            HStack(spacing:15){
                                Image(systemName:item.id==x.id ? "checkmark.circle.fill" : "circle").foregroundStyle(item.id==x.id ? skin.accent:skin.quiet)
                                VStack(alignment:.leading,spacing:4){
                                    Text(KonturLanguage.category(x.name)).fontWeight(.medium)
                                    Text((KonturLanguage.english ? "\(x.purchases) purchases · " : "\(x.purchases) Käufe · ")+m.month(x.from,year:true)+" – "+m.month(x.until,year:true)).muted(12)
                                }
                                Spacer();Text(s.money(x.net)).numeric()
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        Rule()
                    }
                    Text(konturText("Ab vier gebuchten Käufen und positiven Nettoausgaben. Hochrechnungen auf künftige Monate bleiben außen vor.")).muted(12)
                }.frame(maxWidth:.infinity,alignment:.leading)
                VStack(alignment:.leading,spacing:17){
                    Text(KonturLanguage.category(item.name)).subheading()
                    Stepper((KonturLanguage.english ? "Purchases to replace   \(count)" : "Käufe ersetzen   \(count)"),value:$count,in:2...max(2,item.maximum)).disabled(item.maximum<=2)
                    HStack{Text(konturText("Ersatz je Kauf"));Spacer();TextField("0,00",text:$cost).frame(width:80).multilineTextAlignment(.trailing);Text(s.unit)}
                    Rule()
                    if let cents=SharedReport.cents(cost),let x=item.effect(replacing:count,costEach:cents){
                        Text(konturText("Mögliche Entlastung im Zeitraum")).muted()
                        Text(s.money(x.lowerBound)+" – "+s.money(x.upperBound)).numeric(23).foregroundStyle(skin.accent)
                            .lineLimit(1).minimumScaleFactor(0.6)
                        if x.lowerBound<0{Text(konturText("Bei günstigen Käufen können die Ersatzkosten höher ausfallen.")).muted(12)}
                        Text(konturText("Gezahlte Ersatzkosten im Modell   ")+s.money(count*cents)).muted(12)
                    }else{Text(konturText("Bitte Anzahl und Ersatzkosten prüfen.")).foregroundStyle(skin.signal)}
                    Action(konturText("Buchungen ansehen"),"list.bullet",.outline){s.browse(.spending,category:item.name)}
                    if !s.companion{
                        let i=r.budgetIndex(unit:s.unit,category:item.name,month:r.month) ?? r.budgetIndex(unit:s.unit,category:item.name,month:nil)
                        Action(i==nil ? konturText("Budget anlegen"):konturText("Budget bearbeiten"),i==nil ? "plus":"pencil",.solid){
                            let category=i.map{ r.body.plan.budgets[$0].category } ?? item.name
                            s.edit(.budget(i ?? -1,category))
                        }.disabled(!s.allowed)
                    }
                }.padding(23).card().frame(width:359)
            }
        }else{
            Text(konturText("Noch zu wenige vergleichbare Käufe in ")+s.unit+".").subheading()
            Text(konturText("Sobald mindestens vier Käufe einer Kategorie vorliegen, kannst du Ersatzkosten testen.")).muted()
            Action(konturText("Buchungen"),"arrow.right",.outline){s.browse(.spending)}
        }
    }
    @ViewBuilder private var forecast:some View{
        Text(konturText("Drei Monate planen, drei Monate vergleichen")).subheading()
        Text((KonturLanguage.english ? "Data from \(m.data.observedMonths) of six complete months · " : "Daten aus \(m.data.observedMonths) von sechs abgeschlossenen Monaten · ")+m.visibleMonths).muted()
        if m.data.canCompare{
            PaceSwitch()
            if m.plan.steps.isEmpty {Text(konturText("Keine passende Reduktion in den erkannten Kategorien.")).muted()}
            ForEach(m.plan.steps){step in
                HStack{
                    Glyph(group:step.category)
                    Text(step.category.displayTitle)
                    Spacer()
                    Text(konturText("Limit im Modell   ")+s.money(step.cap)).numeric()
                }
                Rule()
            }
            ReplayCard()
            Text(konturText("Die Modellziele sind Annahmen dieser Sitzung. Dauerhafte Budgets legst du in Planung fest.")).muted()
        }else{
            Text(konturText("Für stabile Monatslimits fehlen noch Käufe aus mehreren Monaten. Du kannst stattdessen mit den vorhandenen Buchungen rechnen.")).muted()
            Action(konturText("Käufe ersetzen"),"arrow.right",.outline){s.scenarioTab=0}
        }
    }
}

struct SharedAgentPanel:View{
    @State private var tools: Set<String> = ["spending_clusters", "explain_changes", "recurring_costs"]
    @State private var minutes = 5
    @EnvironmentObject var s:SharedSession
    @EnvironmentObject var m:Workspace
    @Environment(\.konturPalette) var skin
    let r:SharedReport
    var body:some View{
        HStack(alignment:.top,spacing:34){
            VStack(alignment:.leading,spacing:18){
                HStack(spacing:15){HorizonGlyph(.orbit).frame(width:58,height:58)
                    Text(konturText("Frag deinen Finanzagenten")).font(.system(size:24,weight:.medium)).tracking(-0.65)
                }
                Text(konturText("Dein bestehendes Plugin verwendet die freigegebenen Daten aus dem Web. Diese Fragen enthalten keine deiner Kontoinformationen.")).muted(14).lineSpacing(3)
                ForEach([
                    konturText("Welche drei Ausgaben haben sich zuletzt am stärksten verändert? Trenne Rückerstattungen, Umbuchungen und offene Fälle."),
                    konturText("Welche regelmäßigen Abbuchungen sind teurer geworden? Zeige mir Belege und mögliche Überschneidungen."),
                    konturText("Wie verändert sich mein Spielraum in den nächsten 30 Tagen? Markiere fehlende Salden und lass Kreditrahmen außen vor.")
                ],id:\.self){question in
                    Button{m.copy(question,tag:question)}label:{
                        HStack(spacing:14){Text(question).multilineTextAlignment(.leading).lineSpacing(2)
                            Spacer();Image(systemName:m.copyID==question ? "checkmark":"doc.on.doc").foregroundStyle(skin.accent)}
                         .contentShape(Rectangle())
                    }.buttonStyle(.plain).help(konturText("Frage kopieren"))
                    Rule()
                }
                Action(konturText("Zugriff im Web verwalten"),"safari",.outline){s.openWeb()}
            }.frame(maxWidth:.infinity,alignment:.leading)
            VStack(alignment:.leading,spacing:16){
                Text(konturText("Cumulus · Lokaler MCP")).subheading()
                if s.companion{
                    if m.active{
                        Text(konturText("Summen freigegeben")).foregroundStyle(skin.accent)
                        if let e=m.expiry{Text(konturText("Spätestens bis ")+e.formatted(date:.omitted,time:.shortened)).muted()}
                        Action(konturText("Freigabe beenden"),"lock",.outline){m.revoke()}
                        SessionReads()
                    }else{
                        Text(konturText("Zugriff gesperrt")).foregroundStyle(skin.quiet)
                        Text(konturText("Für diesen verbundenen Client werden Summen und Häufigkeiten der gewählten Währung freigegeben. Beim Sperren, bei einer Änderung oder nach höchstens 15 Minuten endet der Zugriff.")).muted()
                        ReadChoices(tools: $tools, minutes: $minutes)
                        Action(konturText("Summen in ")+s.unit+konturText(" freigeben"),"lock.open",.solid){
                            s.share(tools: tools, minutes: minutes)
                        }.disabled(s.working || s.needsReload || tools.isEmpty)
                    }
                }else{
                    Text(konturText("Bei einem lokalen MCP-Client öffnest du Cumulus in der Menüleiste und bestätigst dort die Summenfreigabe.")).muted()
                    Action(m.copyID=="config" ? konturText("Kopiert"):konturText("MCP-Konfiguration kopieren"),"doc.on.doc",.outline){m.copy(m.config,tag:"config",local:true)}
                }
                Text(konturText("Der lokale Agent erhält keine Händlernamen, Kontodaten oder Einzelbuchungen. Dein Client kann freigegebene Summen an seinen Modellanbieter senden.")).muted(12)
                Rule()
                Action(konturText("Chat-Auszug prüfen"),"text.document",.outline){s.edit(.brief)}
                if m.proposal != nil || m.suggestion != nil || m.offeredRoutine != nil{
                    Text(konturText("Für diese Sitzung liegt ein Vorschlag vor. Unter Szenarien kannst du ihn vergleichen.")).muted()
                    if let g=m.proposal{
                        Action(konturText("Ziel testen · ")+s.money(g.target),"arrow.right",.solid){m.update(g);s.scenarioTab=1;s.page = .model}
                    }else{
                        Action(konturText("Vergleich öffnen"),"arrow.right",.solid){
                            if m.suggestion != nil{m.acceptSuggestion();s.scenarioTab=2}else{m.seeRoutine(true);s.scenarioTab=3}
                            s.page = .model
                        }
                    }
                }
            }.padding(22).card().frame(width:348)
        }
    }
}
