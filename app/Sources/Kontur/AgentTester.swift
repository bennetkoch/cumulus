import SwiftUI
import KonturCore

struct AgentTester:View {
    @EnvironmentObject var s:SharedSession
    @Environment(\.konturPalette) var skin
    let center:AgentControl
    let scope:AgentScope
    let profile:String?
    @State private var form:AgentQuery
    @State private var raw=false
    @State private var custom=""
    @State private var result=""
    @State private var decoded:AgentAnswer?
    @State private var problem=""
    @State private var previous=[[String:AgentPreview.Argument]]()
    @State private var used=[String:AgentPreview.Argument]()
    @State private var generation=UUID()

    init(center:AgentControl,scope:AgentScope,profile:String?,key:String){
        self.center=center;self.scope=scope;self.profile=profile
        let currency=center.sources.first{scope.accounts.contains($0.id)}?.currency ?? ""
        _form=State(initialValue:AgentQuery(name:key,currency:key=="simulate_cashflow" ? currency:""))
    }
    private var sources:[AgentControl.Source]{center.sources.filter{scope.accounts.contains($0.id)}}
    private var units:[String]{Array(Set(sources.map(\.currency))).sorted()}
    private var day:String{center.version.day}
    private var canSubmit:Bool{(try? arguments()) != nil}
    private func arguments()throws->[String:AgentPreview.Argument]{
        if raw {return try AgentQuery.parse(custom)}
        return try form.arguments(on:day,scope:scope)
    }
    private func wipe(){
        result="";decoded=nil;problem="";previous=[];used=[:];generation=UUID()
    }
    var body:some View {
        VStack(alignment:.leading,spacing:14){
            if !raw {controls}
            Toggle(konturText("Eigene Parameter als JSON"),isOn:Binding(get:{raw},set:{v in
                if v{custom=(try? form.json(on:day,scope:scope)) ?? "{}"}
                raw=v;wipe()
            })).toggleStyle(.switch).controlSize(.small)
            if raw{
                TextField(konturText("Parameter als JSON"),text:$custom,axis:.vertical).lineLimit(1...6)
                    .font(.system(size:12,design:.monospaced)).textFieldStyle(.roundedBorder)
                    .onChange(of:custom){wipe()}
            }
            if !canSubmit{Text(raw ? konturText("Ein JSON-Objekt mit Texten oder ganzen Zahlen eingeben."):konturText("Eingabe prüfen. Beträge haben höchstens zwei Nachkommastellen.")).foregroundStyle(skin.signal)}
            Action(konturText("Vorschau laden"),"eye",.outline){
                if let args=try? arguments(){inspect(args,trail:[])}
            }.disabled(!canSubmit || s.working)
            if !problem.isEmpty{Text(problem).foregroundStyle(skin.signal)}
            if let response=decoded{summary(response)}
        }.onChange(of:form){wipe()}
    }
    @ViewBuilder private var controls:some View{
        if form.canSelectAccount && sources.count>1{
            Picker(konturText("Konto"),selection:$form.account){
                Text(konturText("Alle freigegebenen Konten")).tag("")
                ForEach(sources){a in
                    Text((s.report?.account(a.id)?.title ?? a.id)+" · "+a.currency).tag(a.id)
                }
            }.onChange(of:form.account){form.currency=sources.first{$0.id==form.account}?.currency ?? ""}
        }
        if units.count>1 || form.simulation {
            Picker(konturText("Währung"),selection:$form.currency){
                if !form.simulation{Text(konturText("Alle Währungen")).tag("")}
                ForEach(units,id:\.self){Text($0).tag($0)}
            }.disabled(!form.account.isEmpty)
        }
        if form.ranged || form.simulation{
            Picker(form.simulation ? konturText("Ausblick"):konturText("Zeitraum"),selection:$form.days){
                ForEach(form.simulation ? [30,60,90]:[7,30,90,180,365],id:\.self){v in
                    Text((form.simulation ? "":konturText("Letzte "))+String(v)+konturText(" Tage")).tag(v)
                }
            }
        }
        if form.name=="get_transactions"{
            Picker("Status",selection:$form.status){
                Text(konturText("Alle")).tag("");Text(konturText("Gebucht")).tag("booked")
                Text(konturText("Vorgemerkt")).tag("pending");Text(konturText("Zu prüfen")).tag("review")
            }
            if scope.names{TextField(konturText("Händler (optional)"),text:$form.merchant).textFieldStyle(.roundedBorder)}
        }
        if form.simulation{
            LabeledContent(konturText("Einmaliger Betrag")){TextField(konturText("z. B. −120,00"),text:$form.adjustment).textFieldStyle(.roundedBorder).frame(width:180)}
            Text(konturText("Minus für eine Ausgabe. Die Simulation speichert nichts.")).muted(12)
        }
    }
    private func inspect(_ args:[String:AgentPreview.Argument],trail:[[String:AgentPreview.Argument]]){
        wipe()
        let id=generation
        do{
            let sample=try AgentPreview(name:form.name,version:center.version,id:profile,scope:profile==nil ? scope:nil,args:args)
            Task{@MainActor in
                do{
                    let answer=try await s.inspect(sample)
                    guard id==generation else{return}
                    decoded=try AgentAnswer.read(answer);result=answer;used=args;previous=trail
                }catch{
                    if id==generation{problem=konturText("Vorschau nicht verfügbar. Freigabe, Parameter und Datenstand prüfen.")}
                }
            }
        }catch{problem=konturText("Eingaben und Freigaben prüfen.")}
    }
    private func summary(_ response:AgentAnswer)->some View{
        VStack(alignment:.leading,spacing:12){
            Rule()
            Text(konturText("Agentenansicht · ")+SharedSession.date(response.as_of)).fontWeight(.medium)
            if response.list.isEmpty{Text(konturText("Keine passenden Einträge.")).muted()}
            ForEach(Array(response.list.prefix(5).enumerated()),id:\.offset){_,row in
                answerRow(row)
            }
            if response.list.count>5{
                Text(konturText("Weitere Einträge in der vollständigen Antwort.")).muted(12)
            }
            if let total=response.total,total>0 {
                let offset:Int={if case .number(let value)=used["offset"]{return max(0,min(value,total))};return 0}()
                HStack{
                    if let back=previous.last {
                        Action(konturText("Zurück"),"chevron.left",.outline){inspect(back,trail:Array(previous.dropLast()))}
                    }
                    Text(response.list.isEmpty ? konturText("Keine weiteren Einträge"):(KonturLanguage.english ? "\(offset+1)–\(offset+response.list.count) of \(total)" : "\(offset+1)–\(offset+response.list.count) von \(total)")).muted(12)
                    if let snapshot=response.snapshot,let next=response.next_offset{
                        Action(konturText("Weiter"),"chevron.right",.outline){
                            var args=used;args["offset"] = .number(next);args["snapshot"] = .text(snapshot)
                            var back=used;back["snapshot"] = .text(snapshot)
                            inspect(args,trail:previous+[back])
                        }
                    }
                }
            }
            DisclosureGroup(konturText("Vollständige Antwort")){
                Text(konturText("Beträge in der kleinsten Währungseinheit")).muted(12)
                Text(verbatim:result).font(.system(size:12,design:.monospaced)).textSelection(.enabled)
                    .frame(maxWidth:.infinity,alignment:.leading)
            }
        }
    }
    private func answerRow(_ row:AgentAnswer.Item)->some View{
        let value=row.value.map{KonturLanguage.amount($0,unit:row.currency)}
        let missing=row.reason != nil || ["get_net_worth","get_balances","get_debts","simulate_cashflow"].contains(form.name)
        return VStack(alignment:.leading,spacing:5){
            HStack{
                Text(verbatim:row.label).lineLimit(2)
                Spacer()
                Text(value ?? (missing ? konturText("Kein Wert"):row.currency)).fontWeight(.medium).monospacedDigit()
            }
            if let basis=row.basis{Text((["CLBD","ITBD"].contains(basis) ? konturText("Buchsaldo · "):konturText("Referenz · "))+basis+" · "+SharedSession.date(row.as_of ?? "")).muted(12)}
            if let date=row.date{Text(SharedSession.date(date)+(row.status=="review" ? konturText(" · Prüfen"):row.status=="pending" ? konturText(" · Vorgemerkt"):"")).muted(12)}
            if let income=row.current?.income,let spending=row.current?.spending{
                Text(konturText("Einnahmen ")+KonturLanguage.amount(income,unit:row.currency)+konturText(" · Ausgaben ")+KonturLanguage.amount(spending,unit:row.currency)).muted(12)
            }
            if case .period(let delta)=row.change,let change=delta.spending{
                Text(konturText("Veränderung der Ausgaben ")+KonturLanguage.amount(change,unit:row.currency)).muted(12)
            }
            if form.name=="get_subscriptions"{subscription(row)}
            if let ref=row.references?.first{observation(ref,row.currency)}
            if row.reason != nil{Text(konturText("Die Daten oder Freigaben reichen für diese Berechnung nicht aus.")).muted(12)}
            if let pending=row.pending,let review=row.review{Text((KonturLanguage.english ? "\(review) to review · \(pending) pending" : "\(review) zu prüfen · \(pending) vorgemerkt")).muted(12)}
            if let flags=row.flags,!flags.isEmpty{Text((KonturLanguage.english ? "Data quality notes · \(flags.count)" : "Hinweise zur Datenqualität · \(flags.count)")).foregroundStyle(skin.signal).font(.caption)}
        }.padding(13).card(skin.wash)
    }
    @ViewBuilder private func subscription(_ row:AgentAnswer.Item)->some View{
        let state=row.status=="confirmed" ? konturText("Bestätigtes Abo"):konturText("Mögliche Serie")
        let detail=row.last_seen.map{konturText("Zuletzt am ")+SharedSession.date($0)} ?? konturText("Planbetrag")
        Text(state+" · "+detail).muted(12)
        if case .price(let n)=row.change,n != 0{
            Text(konturText("Preisänderung ")+(n>0 ? "+":"")+KonturLanguage.amount(n,unit:row.currency)).muted(12)
        }
        if let next=row.next_90d{Text(konturText("Geplant für ")+SharedSession.date(next)).muted(12)}
    }
    @ViewBuilder private func observation(_ ref:AgentAnswer.Reference,_ unit:String)->some View{
        let type=ref.status=="available_may_include_credit" ? konturText("Verfügbar, ggf. inkl. Kredit"):ref.status=="derived_not_booked" ? konturText("Abgeleitet"):konturText("Beobachtung")
        if let n=ref.amount{
            Text(type+" · "+KonturLanguage.amount(n,unit:unit)+" · "+SharedSession.date(ref.as_of ?? "")).muted(12)
        }
    }
}
