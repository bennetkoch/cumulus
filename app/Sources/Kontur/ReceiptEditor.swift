import SwiftUI
import AppKit
import UniformTypeIdentifiers
import KonturCore

struct ReceiptEditor:View{
    @EnvironmentObject var s:SharedSession
    @Environment(\.konturPalette) var skin
    let report:SharedReport
    let library:ReceiptLibrary
    let request:SharedSheet
    let page:ReceiptPage
    @State private var ready=false
    @State private var date=Date()
    @State private var unit="EUR"
    @State private var seller=""
    @State private var reference=""
    @State private var amount=""
    @State private var query=""
    @State private var selected=""
    @State private var allocation=""
    @State private var upload:ReceiptAttachment?
    @State private var selectionError=""
    @State private var editing=false
    @State private var confirmed=false
    private var active:Bool{s.allowed && s.sheet?.id==request.id && s.report?.revision==library.version}
    private static let iso:DateFormatter = {
        let f=DateFormatter();f.locale=Locale(identifier:"en_US_POSIX")
        f.calendar=Calendar(identifier:.gregorian);f.dateFormat="yyyy-MM-dd";f.isLenient=false
        return f
    }()
    private var today:Date{ Self.iso.date(from:report.revision.day) ?? Date() }
    private var day:String{Self.iso.string(from:date)}
    private var value:Int{ AgentControl.signedMinor(amount) ?? 0 }
    private var part:Int{ AgentControl.signedMinor(allocation) ?? 0 }
    private var doc:ReceiptLibrary.Document?{
        if case .details(let id)=page{return library.documents.first{$0.id==id}}
        return nil
    }
    private var original:ReceiptLibrary.Document?{
        let id:String?
        if case .create(let parent)=page{id=parent}else{id=doc?.original}
        return library.documents.first{$0.id==id}
    }
    private var label:String{seller.trimmingCharacters(in:.whitespacesAndNewlines)}
    private var ref:String{reference.trimmingCharacters(in:.whitespacesAndNewlines)}
    var body:some View{
        VStack(alignment:.leading,spacing:16){
            if let doc,!editing{
                details(doc)
            }else{form}
            if !selectionError.isEmpty{Text(selectionError).foregroundStyle(skin.signal).fixedSize(horizontal:false,vertical:true)}
        }.onAppear{if !ready{prepare()}}
    }
    private func prepare(){
        ready=true
        let source=doc ?? original
        date=Self.iso.date(from:doc?.date ?? report.revision.day) ?? today
        unit=source?.currency ?? s.unit;seller=source?.seller ?? ""
        reference=doc?.reference ?? "";amount=doc.map{KonturLanguage.decimal(abs($0.amount))} ?? ""
        upload=nil;confirmed=false;selectionError=""
    }
    private func creditLimit(_ parent:ReceiptLibrary.Document)->Int{
        var remaining=parent.amount
        for x in library.documents where x.original==parent.id && !x.isArchived && x.id != doc?.id {
            if x.amount >= 0 || -x.amount>remaining { return 0 }
            remaining+=x.amount
        }
        return remaining
    }
    private var valid:Bool{
        guard value>0,value<=999_999_999_999_999,!label.isEmpty,label.utf8.count<=230,label.count<=90,ref.count<=48,
              day<=report.revision.day else{return false}
        if let original{return original.date<=day && value<=creditLimit(original)}
        return true
    }
    private var form:some View{
        VStack(alignment:.leading,spacing:16){
            if let original{
                Text(konturText("Zu ")+original.seller+" · "+SharedSession.date(original.date)).fontWeight(.medium)
                Text(konturText("Bis zu ")+KonturLanguage.amount(creditLimit(original),unit:unit)+konturText(" gutschreiben.")).muted()
            }
            TextField(konturText("Anbieter"),text:$seller)
            TextField(konturText("Referenz (optional)"),text:$reference)
            DatePicker(konturText("Belegdatum"),selection:$date,in:...today,displayedComponents:.date)
            HStack{
                Text(original==nil ? konturText("Betrag"):konturText("Gutschrift")).fontWeight(.medium)
                Spacer()
                TextField("0,00",text:$amount).frame(width:130)
                Picker(konturText("Währung"),selection:$unit){
                    ForEach(Array(Set(report.units+[unit])).sorted(),id:\.self){Text($0).tag($0)}
                }.labelsHidden().frame(width:90).disabled(original != nil)
            }
            if doc==nil{fileChoice}
            Text(konturText("Die Zuordnung zu einer Buchung folgt separat. Der Beleg verändert keine Umsätze.")).muted(13).fixedSize(horizontal:false,vertical:true)
            Toggle(konturText("Betrag und Belegdatum geprüft"),isOn:$confirmed)
            HStack{
                Action(doc==nil ? konturText("Beleg speichern"):konturText("Änderung speichern"),"checkmark",.solid){
                    guard active,valid,confirmed else{return}
                    s.save(.receipt(.create(id:doc?.id,date:day,currency:unit,seller:label,
                        amount:original==nil ? value:-value,reference:ref.isEmpty ? nil:ref,original:original?.id,
                        attachment:doc==nil ? upload:nil)),from:request)
                }.disabled(!valid || !confirmed || !active)
                if editing {Action(konturText("Zurück"),"arrow.left",.outline){editing=false;prepare()}}
            }
        }.onChange(of:amount){confirmed=false}.onChange(of:date){confirmed=false}
        .onChange(of:seller){confirmed=false}.onChange(of:reference){confirmed=false}.onChange(of:unit){confirmed=false}
    }
    @ViewBuilder private func details(_ d:ReceiptLibrary.Document)->some View{
        let links=library.links(for:d.id)
        VStack(alignment:.leading,spacing:7){
            HStack{Text(d.seller).subheading();Spacer();Text(KonturLanguage.amount(d.amount,unit:d.currency)).numeric(20)}
            Text(SharedSession.date(d.date)+(d.reference.map{"  ·  "+$0} ?? "")).muted()
            Text(d.isArchived ? konturText("Archiv"):d.closed ? konturText("Vollständig zugeordnet"):d.problem ? konturText("Verknüpfung prüfen"):
                konturText("Offen  ·  ")+KonturLanguage.amount(d.remaining,unit:d.currency)).foregroundStyle(d.problem ? skin.signal:skin.accent)
        }.padding(17).card()
        HStack{
            if library.canEdit(d){Action(konturText("Bearbeiten"),"pencil",.outline){prepare();editing=true}}
            if d.amount>0 && !d.isArchived && creditLimit(d)>0{
                Action(konturText("Gutschrift"),"arrow.uturn.left",.outline){s.edit(.receipt(.create(d.id)))}
            }
            if links.isEmpty && !library.documents.contains(where:{$0.original==d.id && !$0.isArchived}){
                Action(d.isArchived ? konturText("Wiederherstellen"):konturText("Archivieren"),"archivebox",.outline){
                    confirm(d.isArchived ? konturText("Beleg wiederherstellen?"):konturText("Beleg archivieren?"),.archive(d.id,archived:!d.isArchived))
                }
            }
        }.disabled(!active)
        if !links.isEmpty{
            Rule()
            Text(konturText("Zuordnungen")).subheading()
            ForEach(links){l in
                let row=report.body.entries.first{$0.id==l.transaction}
                HStack{
                    VStack(alignment:.leading){
                        Text(row?.headline ?? konturText("Buchung prüfen")).lineLimit(1)
                        Text(l.valid ? SharedSession.date(row?.date ?? ""):konturText("Nicht mehr gültig")).muted()
                    }
                    Spacer()
                    Text(KonturLanguage.amount(l.amount,unit:d.currency)).monospacedDigit()
                    Action(konturText("Lösen"),"link",.outline){
                        confirm(konturText("Zuordnung aufheben?"),.unlink(d.id,from:l.transaction))
                    }.disabled(!active)
                }
            }
        }
        if !d.closed && !d.problem && !d.isArchived{allocationForm(d)}
        Rule()
        HStack{
            Text(konturText("Dateien")).subheading()
            Spacer()
            Text("\(d.files.count) / 6").muted()
        }
        ForEach(d.files){file in
            HStack{
                Image(systemName:"doc")
                Text(ReceiptFiles.format(file.type)+" · "+ReceiptFiles.size(file.size))
                Spacer()
                Action(konturText("Sichern …"),"square.and.arrow.down",.outline){saveFile(file,d.id)}.disabled(!active)
            }
        }
        if !d.isArchived && d.files.count<6 {
            fileChoice
            if let upload{
                Action(konturText("Datei hinzufügen"),"paperclip",.solid){confirm(konturText("Datei zum Beleg hinzufügen?"),.append(d.id,file:upload))}.disabled(!active)
            }
        }
    }
    private func rowTitle(_ r:SharedReport.Transaction)->String{
        [SharedSession.date(r.date),String(r.headline.prefix(24)), KonturLanguage.amount(r.amount,unit:r.currency),
         report.account(r.account)?.title ?? r.account].joined(separator:" · ")
    }
    private func allocationForm(_ d:ReceiptLibrary.Document)->some View{
        let rows=library.candidates(for:d,in:report)
        let needle=query.trimmingCharacters(in:.whitespacesAndNewlines)
        let filtered=rows.filter{r in needle.isEmpty || [r.merchant,r.date,SharedSession.date(r.date),r.account,report.account(r.account)?.title ?? "",
            KonturLanguage.amount(r.amount,unit:r.currency)].joined(separator:" ").localizedCaseInsensitiveContains(needle)}
        return VStack(alignment:.leading,spacing:13){
            Rule()
            Text(konturText("Buchung zuordnen")).subheading()
            if rows.isEmpty{
                Text(konturText("Keine passende gebuchte Position mit offenem Betrag. Prüfe Währung und Buchungsart.")).muted().fixedSize(horizontal:false,vertical:true)
            }else{
                TextField(konturText("Händler, Konto, Betrag oder Datum"),text:$query).onChange(of:query){selected="";allocation=""}
                Picker(konturText("Buchung"),selection:$selected){
                    Text(konturText("Bitte wählen")).tag("")
                    ForEach(Array(filtered.prefix(80))){ r in
                        Text(rowTitle(r)).tag(r.id)
                    }
                }.onChange(of:selected){
                    if let row=rows.first(where:{$0.id==selected}){allocation=KonturLanguage.decimal(min(d.remaining,library.unassigned(row)))}
                }
                if filtered.count>80{Text((KonturLanguage.english ? "80 of \(filtered.count) matches. Narrow your search to see others." : "80 von \(filtered.count) Treffern. Suche eingrenzen, um weitere zu sehen.")).muted(12)}
                if let r=rows.first(where:{$0.id==selected}){
                    HStack{
                        Text(konturText("Teilbetrag · ")+d.currency)
                        TextField("0,00",text:$allocation).frame(width:110)
                        Spacer()
                        Action(konturText("Zuordnen"),"link",.solid){
                            confirm(KonturLanguage.amount(part,unit:d.currency)+konturText(" zuordnen?"),.assign(d.id,to:r.id,amount:part))
                        }.disabled(!active || part<1 || part>min(library.unassigned(r),d.remaining))
                    }
                }
            }
        }
    }
    private var fileChoice:some View{
        VStack(alignment:.leading,spacing:7){
            HStack{
                Action(upload==nil ? konturText("Datei auswählen …"):konturText("Neu wählen …"),"paperclip",.outline){pick()}.disabled(!active)
                if let upload{
                    Text(ReceiptFiles.format(upload.type)+" · "+ReceiptFiles.size(upload.size))
                    Action(konturText("Entfernen"),"xmark",.outline){self.upload=nil;confirmed=false}
                }
            }
            Text(konturText("PDF, JPEG oder PNG bis 2 MiB. Die Originaldatei enthält möglicherweise Standortdaten.")).muted(12).fixedSize(horizontal:false,vertical:true)
        }
    }
    private func confirm(_ message:String,_ action:ReceiptEdit){
        guard active,s.validateTime() else{return}
        let p=NSAlert();p.messageText=message
        p.informativeText=konturText("Die Änderung wird im gemeinsamen Datenbestand gespeichert.")
        p.addButton(withTitle:konturText("Übernehmen"));p.addButton(withTitle:konturText("Abbrechen"))
        if p.runModal() == .alertFirstButtonReturn && active && s.validateTime(){s.save(.receipt(action),from:request)}
    }
    private func pick(){
        guard active,s.validateTime() else{return}
        let p=NSOpenPanel();p.allowedContentTypes=[.pdf,.png,.jpeg];p.canChooseDirectories=false;p.allowsMultipleSelection=false
        guard p.runModal() == .OK,let url=p.url,active,s.validateTime() else{return}
        upload=nil;confirmed=false;selectionError=""
        do{upload=try ReceiptFiles.read(url)}
        catch{selectionError=konturText("Datei abgelehnt. Bitte Format und Größe prüfen.")}
    }
    private func saveFile(_ file:ReceiptLibrary.Attachment,_ id:String){
        guard active,s.validateTime() else{return}
        let p=NSSavePanel()
        p.allowedContentTypes=[ReceiptFiles.unit(file.type)]
        p.message=konturText("Die gespeicherte Kopie ist unverschlüsselt. Wähle einen privaten Ordner und einen neuen Dateinamen.")
        p.nameFieldStringValue=konturText("Beleg-")+(doc?.date ?? "Cumulus")+"."+ReceiptFiles.format(file.type).lowercased()
        guard p.runModal() == .OK,let url=p.url,active,s.validateTime() else{return}
        s.download(file,document:id,to:url,from:request)
    }
}
