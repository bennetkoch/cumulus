import AppKit
import SwiftUI
import KonturCore
import UniformTypeIdentifiers
import Darwin

enum InventoryPage{
    case asset(String?),account,balance(String),entry,statement,export([SharedReport.Transaction])
    var title:String{
        switch self{
        case .asset(let id):id==nil ? konturText("Wert erfassen"):konturText("Wert bearbeiten")
        case .account:konturText("Manuelles Konto")
        case .balance:konturText("Referenzsaldo")
        case .entry:konturText("Buchung erfassen")
        case .statement:konturText("Datei abgleichen")
        case .export:konturText("Auswahl exportieren")
        }
    }
}
private let iconCatalog=[("bank","Bank","building.columns"),("wallet",konturText("Geldbörse"),"wallet.pass"),
        ("card",konturText("Karte"),"creditcard"),("chart",konturText("Kurs"),"chart.line.uptrend.xyaxis"),
        ("coins",konturText("Münzen"),"centsign.circle"),("home",konturText("Haus"),"house"),("car",konturText("Auto"),"car"),
        ("gem",konturText("Edelstein"),"diamond"),("box",konturText("Paket"),"shippingbox"),("globe",konturText("Welt"),"globe"),
        ("leaf",konturText("Blatt"),"leaf"),("target",konturText("Ziel"),"target")]
private let colors:[(String,String,Color)]=[("mint",konturText("Minze"),.mint),("teal",konturText("Petrol"),.teal),("blue",konturText("Blau"),.blue),
        ("violet",konturText("Violett"),.purple),("rose","Rose",.pink),("amber",konturText("Bernstein"),.orange),("slate",konturText("Schiefer"),.gray)]
extension SharedReport.Account{
    var defaultIcon:String{["card":"card","wallet":"wallet","investment":"chart","loan":"coins"][kind] ?? "bank"}
    var defaultColor:String{linked ? "mint":"slate"}
}
struct ChoiceMark:View{
    @Environment(\.konturPalette) var skin
    let icon,tint:String
    var size:CGFloat=40
    var body:some View{
        let color=colors.first(where:{$0.0==tint})?.2 ?? skin.accent
        Image(systemName:iconCatalog.first(where:{$0.0==icon})?.2 ?? "creditcard")
            .font(.system(size:size*0.44,weight:.medium)).foregroundStyle(skin.dark ? color:skin.text)
            .frame(width:size,height:size).background(color.opacity(0.15),in:RoundedRectangle(cornerRadius:size*0.29))
            .accessibilityHidden(true)
    }
}
struct MarkPickers:View{
    @Binding var icon:String
    @Binding var tint:String
    var body:some View{
        HStack(spacing:12){
            ChoiceMark(icon:icon,tint:tint)
            Picker(konturText("Symbol"),selection:$icon){
                ForEach(iconCatalog,id:\.0){v in Label(v.1,systemImage:v.2).tag(v.0)}
            }
            Picker(konturText("Farbe"),selection:$tint){
                ForEach(colors,id:\.0){v in Text(v.1).tag(v.0)}
            }
        }
    }
}
struct InventoryEditor:View {
    @EnvironmentObject var s:SharedSession
    @Environment(\.konturPalette) private var skin
    let report:SharedReport
    let request:SharedSheet
    let page:InventoryPage
    @State private var name=""
    @State private var currency="EUR"
    @State private var alias=""
    @State private var kind="cash"
    @State private var source="statement"
    @State private var category=""
    @State private var amount=""
    @State private var date=Date()
    @State private var confirmed=false
    @State private var names=false
    @State private var neutralAccounts=false
    @State private var asJSON=false
    @State private var icon="chart"
    @State private var tint="blue"
    @State private var position=0
    @State private var newID=UUID().uuidString.lowercased()
    @State private var remove=false
    @State private var ready=false
    @State private var error=""
    @State private var statement:Statement?
    @State private var selected=Set<Int>()
    @State private var onlyNew=false
    private var free:[SharedReport.Account]{report.body.accounts.filter{!$0.linked}}
    private var trimmed:String{name.trimmingCharacters(in:.whitespacesAndNewlines)}
    private var number:Int?{AgentControl.signedMinor(amount)}
    private var active:Bool{s.allowed && !s.hidden && s.sheet?.id==request.id && s.report?.revision==request.version}
    private static var formatter:DateFormatter{
        let f=DateFormatter();f.locale=Locale(identifier:"en_US_POSIX");f.calendar=Calendar(identifier:.gregorian)
        f.timeZone=TimeZone(identifier:"Europe/Berlin");f.dateFormat="yyyy-MM-dd";return f
    }
    private var today:Date{Self.formatter.date(from:report.revision.day) ?? Date()}
    private var day:String{Self.formatter.string(from:date)}
    var body:some View{
        VStack(alignment:.leading,spacing:17){
            switch page{
            case .asset(let id):asset(id)
            case .account:manualAccount
            case .balance(let key):if let item=report.account(key),!item.linked{reference(item)}
            case .entry:entry
            case .statement:compare
            case .export(let entries):exportView(entries)
            }
            if !error.isEmpty{Text(error).foregroundStyle(skin.signal)}
        }.onAppear{initialize()}.environment(\.locale,KonturLanguage.locale)
         .environment(\.timeZone,Self.formatter.timeZone)
    }
    private var dated:some View{
        DatePicker(konturText("Stichtag"),selection:$date,in:...today,displayedComponents:.date)
    }
    private var amountField:some View{
        LabeledContent(konturText("Betrag · ")+currency){TextField("0,00",text:$amount).frame(width:167)}
    }
    private var check:some View{
        Toggle(konturText("Konto, Datum und Vorzeichen geprüft"),isOn:$confirmed)
    }
    private func save(_ caption:String,_ edit:InventoryChange,enabled:Bool)->some View{
        Action(s.saving ? konturText("Speichern …"):caption,"checkmark",.solid){
            guard active else{return}
            s.save(.inventory(edit),from:request)
        }.disabled(!active || !enabled || !ready)
    }
    private var manualAccount:some View{
        Group {
            TextField(konturText("Kontokürzel"),text:$alias)
            Text(konturText("Ein eindeutiges Kürzel mit 2 bis 48 Zeichen, etwa „reisekasse“. Kleinbuchstaben, Ziffern, Minus und Unterstrich sind möglich. Keine Kontonummer angeben.")).muted()
            Picker(konturText("Kontotyp"),selection:$kind){
                Text(konturText("Zahlungskonto / Bargeld")).tag("cash");Text(konturText("Karte")).tag("card");Text("Wallet").tag("wallet")
                Text(konturText("Kredit")).tag("loan");Text(konturText("Anlage")).tag("investment")
            }
            Picker(konturText("Währung"),selection:$currency){
                ForEach(Importer.currencies.sorted(),id:\.self){Text($0).tag($0)}
            }
            Text(konturText("Der Saldo bleibt offen. Vorhandene Einzelprofile erhalten keinen Zugriff. Prüfe die Freigaben von Zugängen, die alle Konten sehen.")).muted()
            let valid=alias.range(of:#"^[a-z][a-z0-9_-]{1,47}\z"#,options:.regularExpression) != nil &&
                alias.range(of:"[0-9]{5}",options:.regularExpression)==nil && report.account(alias)==nil
            save(konturText("Konto anlegen"),.account(alias:alias,kind:kind,currency:currency),enabled:valid)
        }
    }
    @ViewBuilder private func asset(_ id:String?)->some View{
        let old=report.body.assets.first{$0.id==id}
        let maxPosition=report.body.assets.count-(old==nil ? 0:1)
        TextField(konturText("Bezeichnung"),text:$name)
        Picker(konturText("Anlageart"),selection:$kind){
            Text(konturText("Wertpapiere")).tag("securities");Text(konturText("Kryptowert")).tag("crypto");Text(konturText("Immobilie")).tag("property")
            Text(konturText("Fahrzeug")).tag("vehicle");Text(konturText("Sachwert")).tag("tangible");Text(konturText("Bargeld")).tag("cash");Text(konturText("Sonstiges")).tag("other")
        }
        MarkPickers(icon:$icon,tint:$tint)
        HStack{
            Picker(konturText("Währung"),selection:$currency){ForEach(report.units,id:\.self){Text($0).tag($0)}}.frame(width:156)
            Spacer()
            amountField
        }
        dated
        Picker(konturText("Position"),selection:$position){ForEach(0...maxPosition,id:\.self){i in Text(String(i+1)).tag(i)}}
        Text(konturText("Nur eine separate Bewertung. Ein Kurs oder Kontostand wird dadurch weder geändert noch automatisch fortgeschrieben.")).muted()
        let value=InventoryChange.Asset(id:id ?? newID,name:trimmed,kind:kind,icon:icon,color:tint,currency:currency,asOf:day,amount:number ?? -1)
        HStack{
            save(konturText("Wert speichern"),.asset(value,position),enabled:!trimmed.isEmpty && trimmed.count<=40 && value.amount>=0 && value.amount<100_000_000_000_000)
            if let id,old != nil{
                Spacer()
                Button(konturText("Entfernen"),role:.destructive){remove=true}
                    .alert(konturText("Diesen eigenen Wert entfernen?"),isPresented:$remove){
                        Button(konturText("Abbrechen"),role:.cancel){}
                        Button(konturText("Entfernen"),role:.destructive){s.save(.inventory(.removeAsset(id)),from:request)}
                    }message:{ Text(konturText("Die Bewertung wird auf Mac und Web entfernt. Es werden keine Wertpapiere oder anderen Anlagen verkauft.")) }
            }
        }
    }
    @ViewBuilder private func reference(_ a:SharedReport.Account)->some View{
        Text(a.title+" · "+a.currency).fontWeight(.medium)
        if let old=a.asOf{Text(konturText("Bisheriger Stichtag ")+SharedSession.date(old)).muted()}
        amountField
        dated
        Picker(konturText("Nachweis"),selection:$source){
            Text(konturText("Abrechnung / Auszug")).tag("statement");Text(konturText("Kontostand in der App")).tag("app")
            if a.kind=="cash"{Text(konturText("Gezähltes Bargeld")).tag("cash")}
        }
        Text(konturText("Nur belegte Salden. Schulden mit Minuszeichen erfassen. Verfügungsrahmen und vorgemerkte Umsätze bleiben außen vor.")).muted()
        check
        let valid=(a.asOf ?? "")<=day && number != nil && (a.kind != "loan" || (number ?? 1)<=0)
        save(konturText("Referenz speichern"),.reference(account:a.account,on:day,amount:number ?? 0,source:source),enabled:confirmed && valid)
    }
    @ViewBuilder private var entry:some View{
        if free.isEmpty{Text(konturText("Bitte zuerst ein manuelles Konto anlegen.")).muted()}
        else{
            Picker(konturText("Konto"),selection:$alias){
                ForEach(free){a in Text(a.title+" · "+a.currency).tag(a.id)}
            }.onChange(of:alias){currency=report.account(alias)?.currency ?? s.unit;confirmed=false}
            TextField(konturText("Händler oder Gegenpartei"),text:$name)
            TextField(konturText("Kategorie (optional)"),text:$category)
            Picker(konturText("Buchungsart"),selection:$kind){
                Text(konturText("Kauf")).tag("purchase");Text(konturText("Einnahme")).tag("income");Text(konturText("Erstattung")).tag("refund")
                Text(konturText("Umbuchung")).tag("transfer");Text(konturText("Kreditausgleich")).tag("repayment");Text(konturText("Sonstige")).tag("other")
            }
            amountField
            DatePicker(konturText("Buchungstag"),selection:$date,in:...today,displayedComponents:.date)
            Text(konturText("Ausgaben mit Minuszeichen. Dieser Eintrag wird als gebucht erfasst.")).muted()
            check
            let n=number ?? 0,cat=category.trimmingCharacters(in:.whitespacesAndNewlines)
            let ok=n != 0 && (kind != "purchase" || n<0) && (!["income","refund"].contains(kind) || n>0)
            save(konturText("Eintrag speichern"),.entry(account:alias,on:day,amount:n,merchant:trimmed,kind:kind,category:cat.isEmpty ? nil:cat),
                 enabled:ok && !alias.isEmpty && !trimmed.isEmpty && confirmed)
        }
    }
    @ViewBuilder private var compare:some View{
        HStack{
            Action(konturText("Cumulus-JSON öffnen"),"doc",.outline){chooseStatement()}
            Button(konturText("Weitere Formate im Web")){s.openWeb("journal")}.buttonStyle(.plain).foregroundStyle(skin.accent)
        }
        if let view=statement {
            let title=report.account(view.account)?.title ?? view.account
            Text(title+" · "+view.currency+(KonturLanguage.english ? " · \(view.rows.count) entries" : " · \(view.rows.count) Einträge")).fontWeight(.semibold)
            Text(view.linked ? konturText("Verbundene Bank. Nur lokaler Vergleich."):(KonturLanguage.english ? "\(view.candidates.count) new entries. Choose up to 20 for review in the shared workspace." : "\(view.candidates.count) neue Einträge. Wähle bis zu 20 für die gemeinsame Prüfung.")).muted()
            if !view.linked && !view.candidates.isEmpty{
                Toggle(konturText("Nur neue Einträge"),isOn:$onlyNew)
                check
                let command=try? view.edit(selection:selected)
                Action((KonturLanguage.english ? "Send \(selected.count) for review" : "\(selected.count) zur Prüfung übernehmen"),"tray.and.arrow.down",.solid){
                    if let command,confirmed,active{s.save(.inventory(command),from:request)}
                }.disabled(!active || !confirmed || command==nil)
            }
            LazyVStack(alignment:.leading,spacing:10){
                ForEach(onlyNew ? view.candidates:view.rows){r in
                    Rule()
                    HStack(spacing:11){
                        if r.outcome == .new{
                            Toggle(konturText("Auswählen"),isOn:Binding(get:{selected.contains(r.id)},set:{enabled in
                                if enabled{selected.insert(r.id)}else{selected.remove(r.id)}
                                confirmed=false
                            })).labelsHidden().disabled(!selected.contains(r.id) && selected.count>=20)
                        }
                        VStack(alignment:.leading,spacing:4){
                            Text(r.item.merchant).lineLimit(1)
                            Text(SharedSession.date(r.item.date)+" · "+konturText(r.outcome.rawValue)).muted(12)
                        }
                        Spacer()
                        Text(KonturLanguage.amount(r.item.amount,unit:view.currency)).numeric(14)
                    }
                }
            }
        }else{
            Text(konturText("Konnektoren liefern ein Konto pro Datei im Format kontur.statement.v1. Kontokürzel und Währung müssen genau übereinstimmen.")).muted()
            Text(konturText("Vorgemerkte und ähnliche Zeilen bleiben lokal. Nur ausdrücklich ausgewählte neue Einträge für manuelle Konten kommen zur Prüfung.")).muted()
        }
    }
    private func chooseStatement(){
        guard active,s.validateTime() else{return}
        let p=NSOpenPanel();p.allowedContentTypes=[.json];p.allowsMultipleSelection=false
        p.canChooseDirectories=false;p.resolvesAliases=false
        guard p.runModal() == .OK,let url=p.url,active,s.validateTime() else{return}
        error="";selected.removeAll();statement=nil;onlyNew=false;confirmed=false
        do{
            let props=try url.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey,.isSymbolicLinkKey])
            guard props.isRegularFile==true,props.isSymbolicLink != true,(1...Statement.maxBytes).contains(props.fileSize ?? 0)
            else {throw SharedIssue.input}
            let fd=Darwin.open(url.path,O_RDONLY|O_NOFOLLOW|O_NONBLOCK|O_CLOEXEC)
            guard fd>=0 else{throw SharedIssue.input}
            let f=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
            defer{try? f.close()}
            let bytes=try f.read(upToCount:Statement.maxBytes+1) ?? Data()
            let result=try Statement(bytes,report:report)
            if active,s.validateTime(){statement=result}
        }catch{self.error=konturText("Datei nicht übernommen. Kontokürzel, Währung, Format und Dateigröße bis 2 MiB prüfen.")}
    }
    @ViewBuilder private func exportView(_ rows:[SharedReport.Transaction])->some View{
        Text((KonturLanguage.english ? "\(rows.count) transactions selected" : "\(rows.count) Buchungen in deiner Auswahl")).subheading()
        Picker("Format",selection:$asJSON){
            Text(konturText("CSV · Tabelle")).tag(false);Text(konturText("JSON · Daten")).tag(true)
        }.pickerStyle(.segmented)
        Toggle(KonturLanguage.english ? "Replace account aliases with neutral labels" : "Kontokürzel durch neutrale Namen ersetzen",isOn:$neutralAccounts)
        Toggle(konturText("Händlernamen einschließen"),isOn:$names)
        Text(konturText("Enthalten sind Datum, Kontokürzel, Währung, Betrag in Cent, Status, Buchungsart und Kategorie.")).muted()
        Text(konturText("Die Datei ist unverschlüsselt. Wähle einen privaten Ordner und beachte eine mögliche Cloud-Synchronisierung.")).foregroundStyle(skin.signal)
        Action(konturText("Datei sichern …"),"square.and.arrow.up",.solid){download(rows)}.disabled(!active || rows.isEmpty)
    }
    private func download(_ rows:[SharedReport.Transaction]){
        guard active,s.validateTime() else{return}
        let p=NSSavePanel()
        p.allowedContentTypes=[asJSON ? .json:.commaSeparatedText]
        p.nameFieldStringValue=(KonturLanguage.english ? "kontur-journal-" : "kontur-buchungen-")+report.revision.day+(asJSON ? ".json":".csv")
        guard p.runModal() == .OK,let url=p.url,active,s.validateTime() else{return}
        do{
            let bytes=try Journal.encode(rows,asOf:report.revision.day,json:asJSON,names:names,neutralAccounts:neutralAccounts)
            guard active,s.validateTime() else{return}
            let fd=Darwin.open(url.path,O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW|O_CLOEXEC,0o600)
            guard fd>=0 else{throw SharedIssue.input}
            let f=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
            do{try f.write(contentsOf:bytes);try f.synchronize();try f.close()}
            catch{try? f.truncate(atOffset:0);try? f.close();throw error}
            s.sheet=nil;s.note=konturText("Auswahl auf diesem Gerät exportiert.")
        }catch{self.error=konturText("Export fehlgeschlagen. Einen neuen Dateinamen und einen beschreibbaren Ordner wählen.")}
    }
    private func initialize(){
        guard !ready else{return}
        ready=true;currency=s.unit;date=today
        switch page{
        case .asset(let id):
            kind="securities";position=report.body.assets.count
            if let i=report.body.assets.firstIndex(where:{$0.id==id}){
                let value=report.body.assets[i]
                position=i;kind=value.kind;name=value.name;currency=value.currency
                amount=KonturLanguage.decimal(value.amount);icon=value.icon ?? "chart";tint=value.color ?? "slate"
                date=Self.formatter.date(from:value.as_of) ?? today
            }
        case .entry:
            kind="purchase"
            if let a=free.first(where:{$0.currency==s.unit}) ?? free.first{
                alias=a.account;currency=a.currency
            }
        case .balance(let key):
            if let item=report.account(key){currency=item.currency}
        default:break
        }
    }
}
