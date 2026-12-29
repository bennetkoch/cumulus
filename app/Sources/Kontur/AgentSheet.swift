import SwiftUI
import KonturCore

struct AgentSheet:View {
    @Environment(\.konturPalette) private var skin
    @EnvironmentObject var s:SharedSession
    let request:AccessSheet
    @State private var name=""
    @State private var scope=AgentScope()
    @State private var expires=Date()
    @State private var selected=""
    @State private var problem=""
    @State private var confirm=false
    @State private var dirty=false
    @State private var discard=false
    @State private var exact=false
    @State private var pattern=""
    @State private var owner=""
    @State private var kind=""
    @State private var lower=""
    @State private var upper=""
    @State private var prepared:ReaderIdentity?
    @State private var initialized=false
    @State private var step=0
    private var c:AgentControl {request.center}
    private var profile:AgentControl.Profile?{
        switch request.mode{case .profile(let p):p;case .test(let p):p;case .rule:nil}
    }
    private var test:Bool{if case .test=request.mode{return true};return false}
    private var rule:Bool{if case .rule=request.mode{return true};return false}
    private var outdated:Bool{c.version != s.report?.revision || s.needsReload || c.version != s.access?.version}
    private var title:String{test ? konturText("Ansicht dieses Agents"):rule ? konturText("Kategorieregel"):profile==nil ? konturText("MCP-Client verbinden"):konturText("Zugriff bearbeiten")}
    private var boundsOK:Bool{
        if trim(lower).isEmpty && trim(upper).isEmpty{return true}
        guard !owner.isEmpty else{return false}
        let low=AgentControl.signedMinor(lower),high=AgentControl.signedMinor(upper)
        return (low != nil || trim(lower).isEmpty) && (high != nil || trim(upper).isEmpty) &&
            (low ?? Int.min)<=(high ?? Int.max)
    }
    private var valid:Bool{
        !trim(name).isEmpty && (rule ? !trim(pattern).isEmpty && boundsOK :
            !scope.accounts.isEmpty && !scope.tools.isEmpty && Self.iso(expires)>=c.version.day &&
                Self.iso(expires)<=Self.iso(endDate))
    }
    private var startDate:Date{Self.formatter.date(from:c.version.day) ?? Date()}
    private var endDate:Date{Self.calendar.date(byAdding:.day,value:365,to:startDate)!}
    private static var calendar:Calendar{
        var cal=Calendar(identifier:.gregorian);cal.timeZone=TimeZone(identifier:"Europe/Berlin")!;return cal
    }
    private static var formatter:DateFormatter{
        let f=DateFormatter();f.calendar=calendar;f.timeZone=calendar.timeZone
        f.locale=Locale(identifier:"en_US_POSIX");f.dateFormat="yyyy-MM-dd";return f
    }
    private static func iso(_ d:Date)->String{formatter.string(from:d)}
    private func trim(_ x:String)->String{x.trimmingCharacters(in:.whitespacesAndNewlines)}
    private func close(){if dirty{discard=true}else{s.accessSheet=nil}}
    var body:some View{
        VStack(alignment:.leading,spacing:16){
            HStack{
                Text(title).subheading();Spacer()
                if s.working{ProgressView().controlSize(.small)}
                Action(konturText("Schließen"),"xmark",.outline){close()}.disabled(s.saving).keyboardShortcut(.cancelAction)
            }
            if !rule && !test{
                Picker(konturText("Abschnitt"),selection:$step){
                    Text(konturText("Profil")).tag(0)
                    Text((KonturLanguage.english ? "Accounts · \(scope.accounts.count)" : "Konten · \(scope.accounts.count)")).tag(1)
                    Text((KonturLanguage.english ? "Tools · \(scope.tools.count)" : "Werkzeuge · \(scope.tools.count)")).tag(2)
                    Text(konturText("Vorschau")).tag(3)
                }.labelsHidden().pickerStyle(.segmented).controlSize(.large).disabled(s.working)
            }
            Rule()
            ScrollView{
                VStack(alignment:.leading,spacing:16){
                    if rule{ruleEditor}
                    else if test || step==3{preview}
                    else if step==0{identity}
                    else if step==1{accounts}
                    else{tools}
                }.frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,3).padding(.bottom,10)
            }.id(step).disabled(s.working || outdated)
            if outdated{Text(konturText("Der Datenstand hat sich geändert. Schließen und vor dem Speichern erneut öffnen.")).foregroundStyle(skin.signal)}
            else if !problem.isEmpty{Text(problem).foregroundStyle(skin.signal)}
            else if let issue=s.issue{Text(issue).foregroundStyle(skin.signal)}
            if !test{
                Rule()
                HStack{
                    if !rule && step>0{Action(konturText("Zurück"),"arrow.left",.outline){step-=1}}
                    Spacer()
                    if !rule && step<3{
                        Action(konturText("Weiter"),"arrow.right",.solid){step+=1}
                    }else{
                        Action(rule ? konturText("Regel speichern"):konturText("Zugriff freigeben"),"checkmark",.solid){confirm=true}.disabled(!valid)
                    }
                }.disabled(s.working || outdated)
            }
        }.padding(26).frame(width:620,height:rule ? 485:580).background { skin.sheetCanvas }.foregroundStyle(skin.text)
        .font(.system(size:14)).tint(skin.accent).environment(\.locale,KonturLanguage.locale)
        .environment(\.timeZone,Self.calendar.timeZone)
        .onAppear{populate()}
        .alert(rule ? konturText("Regel speichern?"):konturText("Lesezugriff bestätigen?"),isPresented:$confirm){
            Button(konturText("Abbrechen"),role:.cancel){}
            Button(rule ? konturText("Speichern"):konturText("Freigeben")){commit()}
        }message:{
            Text(rule ? konturText("Diese Regel wird im gemeinsamen Datenbestand angewandt.") :
                (KonturLanguage.english ? "“\(trim(name))” will have access to \(scope.accounts.count) accounts with \(scope.tools.count) tools through \(SharedSession.date(Self.iso(expires))). The client may send responses to its model provider." : "„\(trim(name))“ erhält Zugriff auf \(scope.accounts.count) Konten mit \(scope.tools.count) Werkzeugen bis einschließlich \(SharedSession.date(Self.iso(expires))). Der Client kann Antworten an seinen Modellanbieter senden."))
        }
        .alert(konturText("Entwurf verwerfen?"),isPresented:$discard){
            Button(konturText("Zurück"),role:.cancel){};Button(konturText("Verwerfen"),role:.destructive){s.accessSheet=nil}
        }
    }
    private func canShare(_ a:SharedReport.Asset)->Bool{
        scope.tools.contains("get_net_worth") && c.sources.contains{src in
            scope.accounts.contains(src.account) && src.currency==a.currency
        }
    }
    private func changed(){dirty=true;problem=""}
    private func track<T>(_ value:Binding<T>)->Binding<T>{
        Binding(get:{value.wrappedValue},set:{v in value.wrappedValue=v;changed()})
    }
    private func permission(_ key:WritableKeyPath<AgentScope,Bool>)->Binding<Bool>{
        Binding(get:{scope[keyPath:key]},set:{v in
            changed();scope[keyPath:key]=v
            if !scope.receipts{scope.tools.removeAll{$0=="get_receipts"}}
            if !scope.debts{
                scope.tools.removeAll{$0=="get_debts"}
                scope.accounts=scope.accounts.filter{alias in c.sources.contains{$0.account==alias && $0.kind != "loan"}}
            }
            pruneAssets()
        })
    }
    private func pruneAssets(){
        let eligible=Set((s.report?.body.assets ?? []).filter(canShare).map(\.id))
        scope.assets=scope.assets.filter{eligible.contains($0)}
    }
    private func select(_ key:WritableKeyPath<AgentScope,[String]>,_ value:String)->Binding<Bool>{
        Binding(get:{scope[keyPath:key].contains(value)},set:{add in
            changed();scope[keyPath:key].removeAll{$0==value};if add{scope[keyPath:key].append(value)};pruneAssets()
        })
    }
    private func row(_ title:String,_ sub:String,_ selection:Binding<Bool>)->some View{
        HStack(spacing:16){
            VStack(alignment:.leading,spacing:4){
                Text(title).fontWeight(.medium)
                Text(sub).muted(12).fixedSize(horizontal:false,vertical:true)
            }
            Spacer()
            Toggle(title,isOn:selection).toggleStyle(.switch).labelsHidden()
        }.padding(.vertical,2)
    }
    private var identity:some View{
        VStack(alignment:.leading,spacing:14){
            Text(profile?.id=="site" ? konturText("Die Auswahl gilt für die gemeinsame ChatGPT-Verbindung.") :
                konturText("Das Profil erlaubt ausschließlich Leseanfragen. Bankanmeldungen und private Schlüssel werden nicht mit dem Client geteilt.")).muted(14).fixedSize(horizontal:false,vertical:true)
            TextField(konturText("Profilname"),text:track($name)).textFieldStyle(.roundedBorder).controlSize(.large)
            DatePicker(konturText("Gültig bis einschließlich"),selection:track($expires),in:startDate...endDate,displayedComponents:.date)
            Rule()
            row(konturText("Händler- und Plannamen"),konturText("Auch Suchtexte und Namen freigegebener Bewertungen."),permission(\.names))
            row(konturText("Kreditdetails"),konturText("Kreditkonten, Kartensalden und belegte Konditionen."),permission(\.debts))
            row(konturText("Belegdaten"),konturText("Nur vollständig zugeordnete Belege ohne Dateien."),permission(\.receipts))
            Rule()
            Text(konturText("Kategorien und Kontokürzel bleiben lesbar. Einzelsummen können Rückschlüsse auf einen Kontostand erlauben.")).muted(12)
        }
    }
    private var accounts:some View{
        VStack(alignment:.leading,spacing:13){
            Text(konturText("Später hinzugefügte Konten bleiben privat.")).muted()
            HStack{
                Action(konturText("Alle aktuellen Konten"),nil,.outline){scope.accounts=c.sources.filter{scope.debts || $0.kind != "loan"}.map(\.account);changed()}
                Action(konturText("Leeren"),nil,.normal){scope.accounts=[];scope.assets=[];changed()}
            }
            ForEach(c.sources){a in
                let item=s.report?.account(a.account)
                HStack(spacing:13){
                    BankEmblem(item:item,size:34)
                    row(item?.title ?? a.account,a.account+" · "+a.currency+(a.kind=="loan" && !scope.debts ? konturText(" · Kreditdetails erforderlich"):""),select(\.accounts,a.account))
                }.disabled(a.kind=="loan" && !scope.debts)
                Rule()
            }
        }
    }
    private var tools:some View{
        VStack(alignment:.leading,spacing:12){
            Text(konturText("Nur die Werkzeuge ändern sich. Konten und sensible Felder wählst du selbst.")).muted(12)
            HStack(spacing:8){
                ForEach(AgentPreset.allCases){preset in
                    Action(konturText(preset.rawValue),nil,.outline){scope.tools=preset.tools;pruneAssets();changed()}
                }
            }
            Rule()
            ForEach(c.catalog){t in
                let blocked=(t.name=="get_receipts" && !scope.receipts) || (t.name=="get_debts" && !scope.debts)
                row(konturText(t.title),t.name+(blocked ? konturText(" · Erst im Profil freigeben"):""),select(\.tools,t.name)).disabled(blocked)
                if t.name=="simulate_cashflow" && scope.tools.contains(t.name){Text(konturText("Enthält den Anfangssaldo der ausgewählten Zahlungskonten.")).muted(12)}
                Rule()
            }
            if scope.tools.contains("get_net_worth"),let values=s.report?.body.assets,!values.isEmpty{
                Text(konturText("Eigene Bewertungen")).fontWeight(.semibold)
                Text(konturText("Separat je Währung. Bewertungen können bereits in Kontoständen enthalten sein. Nur Werte mit einem gewählten Konto derselben Währung stehen zur Auswahl.")).muted(12)
                ForEach(values){a in
                    row(a.name,a.currency,select(\.assets,a.id)).disabled(!canShare(a))
                }
            }
        }
    }
    private var preview:some View{
        VStack(alignment:.leading,spacing:15){
            Text(test ? name:konturText("Vorschau der Auswahl")).subheading()
            if scope.accounts.isEmpty || scope.tools.isEmpty{Text(konturText("Mindestens ein Konto und ein Werkzeug auswählen.")).muted()}
            else{
                let key=scope.tools.contains(selected) ? selected:scope.tools[0]
                Text((KonturLanguage.english ? "\(scope.accounts.count) accounts · \(scope.tools.count) tools · Through " : "\(scope.accounts.count) Konten · \(scope.tools.count) Werkzeuge · Bis ")+SharedSession.date(Self.iso(expires))).muted()
                if !scope.assets.isEmpty{Text((KonturLanguage.english ? "\(scope.assets.count) separate valuations" : "\(scope.assets.count) separate Bewertungen")).muted(12)}
                Text([scope.names ? konturText("Mit Namen"):konturText("Ohne Namen"),scope.debts ? konturText("Kreditdetails"):konturText("Keine Kreditdetails"),scope.receipts ? konturText("Belegdaten"):konturText("Keine Belegdaten")].joined(separator:"  ·  ")).muted(12)
                Picker(konturText("Werkzeug"),selection:Binding(get:{key},set:{selected=$0;problem=""})){
                    ForEach(c.catalog.filter{scope.tools.contains($0.name)}){item in Text(konturText(item.title)).tag(item.name)}
                }
                AgentTester(center:c,scope:scope,profile:test ? profile?.id:nil,key:key)
                    .id(key)
            }
        }
    }
    private var ruleEditor:some View{
        VStack(alignment:.leading,spacing:15){
            TextField(konturText("Kategorie"),text:track($name)).textFieldStyle(.roundedBorder)
            Picker(konturText("Händler"),selection:track($exact)){Text(konturText("Enthält")).tag(false);Text(konturText("Entspricht genau")).tag(true)}.pickerStyle(.segmented)
            TextField(konturText("Händlerbezeichnung"),text:track($pattern)).textFieldStyle(.roundedBorder)
            Picker(konturText("Konto"),selection:track($owner)){
                Text(konturText("Alle Konten")).tag("")
                ForEach(c.sources){a in Text((s.report?.account(a.id)?.title ?? a.id)+" · "+a.currency).tag(a.id)}
            }
            Picker(konturText("Art"),selection:track($kind)){
                Text(konturText("Alle")).tag("");Text(konturText("Kauf")).tag("purchase");Text(konturText("Einnahme")).tag("income")
                Text(konturText("Erstattung")).tag("refund");Text(konturText("Umbuchung")).tag("transfer")
                Text(konturText("Kreditausgleich")).tag("repayment");Text(konturText("Sonstige")).tag("other")
            }
            let unit=s.report?.account(owner)?.currency ?? ""
            HStack{
                TextField(konturText("Von ")+unit,text:track($lower))
                TextField(konturText("Bis ")+unit,text:track($upper))
            }.textFieldStyle(.roundedBorder)
            if boundsOK{
                Text(konturText("Optional für ein einzelnes Konto. Ausgaben mit Minuszeichen eintragen.")).muted(12)
            }else{
                Text(owner.isEmpty ? konturText("Für eine Betragsgrenze bitte ein Konto wählen."):konturText("Bitte die Beträge und ihre Reihenfolge prüfen.")).foregroundStyle(skin.signal)
            }
        }
    }
    private func populate(){
        guard !initialized else{return}
        initialized=true
        if case .rule(let i)=request.mode{
            if c.processing.rules.indices.contains(i){
                let rule=c.processing.rules[i]
                lower=rule.min_amount.map(SharedReport.decimal) ?? ""
                upper=rule.max_amount.map(SharedReport.decimal) ?? ""
                name=rule.category;exact=rule.exact != nil;pattern=rule.exact ?? rule.contains ?? ""
                owner=rule.account ?? "";kind=rule.kind ?? ""
            }
        }else{
            if let p=profile{
                name=p.name;scope=p.scope
                if !test{scope.accounts=scope.accounts.filter{key in c.sources.contains{$0.id==key}};pruneAssets()}
            }
            expires=profile.flatMap{Self.formatter.date(from:$0.until)}.flatMap{$0>=startDate ? $0:nil} ??
                Self.calendar.date(byAdding:.day,value:29,to:startDate)!
        }
    }
    private func commit(){
        guard valid,!outdated,s.allowed,s.validateTime() else{return}
        if case .rule(let i)=request.mode{
            let rule=AgentControl.Rule(category:trim(name),contains:exact ? nil:trim(pattern),exact:exact ? trim(pattern):nil,
                account:owner.isEmpty ? nil:owner,kind:kind.isEmpty ? nil:kind,min:AgentControl.signedMinor(lower),max:AgentControl.signedMinor(upper))
            s.control(.rule(i,rule),at:c.version);return
        }
        do{
            if profile==nil && prepared==nil{
                guard let target=s.profile?.target else{throw SharedIssue.configuration}
                prepared=try ReaderIdentity.create(target:target)
            }
            guard let id=profile?.id ?? prepared?.id else{throw SharedIssue.configuration}
            s.control(.grant(id:id,name:trim(name),until:Self.iso(expires),scope:scope,publicKey:prepared?.publicKey),at:c.version)
        }catch{problem=konturText("Der separate Geräteschlüssel konnte nicht angelegt werden.")}
    }
}
