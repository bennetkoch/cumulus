import SwiftUI
import KonturCore

struct SharedEditor:View {
    @EnvironmentObject var s:SharedSession
    @EnvironmentObject var m:Workspace
    @Environment(\.konturPalette) var skin
    let report:SharedReport
    let request:SharedSheet
    @State var name=""
    @State var category=""
    @State var choice=""
    @State var value=""
    @State var saved=""
    @State var date=Date()
    @State var monthOnly=false
    @State var confirmed=false
    @State var position=0
    @State var icon="bank"
    @State var tint="slate"
    @State var initialized=false

    private var mismatch:Bool { request.version != report.revision || request.version != s.report?.revision || s.needsReload }
    private var title:String {
        switch request.kind {
        case .appearance:konturText("Einstellungen")
        case .target:konturText("Monatliches Sparziel")
        case .priorities:konturText("Geschützte Kategorien")
        case .transaction:konturText("Buchung")
        case .budget(let i,_):i<0 ? konturText("Neues Budget"):konturText("Budget ändern")
        case .goal(let i):i<0 ? konturText("Neues Sparziel"):konturText("Sparziel ändern")
        case .label:konturText("Anzeige im Web und auf dem Mac")
        case .inventory(let page):page.title
        case .receipt(let page):page.title
        case .brief:konturText("Chat-Auszug")
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:16){
            HStack{
                Text(title).subheading();Spacer()
                Action(konturText("Fertig"),"xmark",.outline){s.sheet=nil}.disabled(s.saving).keyboardShortcut(.cancelAction)
            }
            Rule()
            ScrollView{
                VStack(alignment:.leading,spacing:17){
                    switch request.kind{
                    case .target:
                        Text(konturText("Szenario für diese Sitzung · ")+s.unit).muted()
                        TargetPanel()
                    case .priorities:
                        Text(konturText("Diese Auswahl gilt nur für das Modell in dieser Sitzung.")).muted()
                        Priorities()
                    case .appearance:
                        Toggle(konturText("Nebeneinander arbeiten"),isOn:$s.parallel).toggleStyle(.switch)
                        Text(konturText("Lässt die Übersicht auch beim Wechsel in Safari sichtbar. Gilt bis zum Sperren.")).muted()
                        if let t=s.expires{Text(konturText("Automatische Sperre um ")+t.formatted(date:.omitted,time:.shortened)).muted()}
                        if let p=s.profile {Text(konturText("Gerät  ·  ")+String(p.fingerprint.prefix(12))).muted(12)}
                        Rule()
                        LookEditor()
                    case .brief:
                        let brief=ChatBrief(m.data,goal:m.goal,topic:.drivers)
                        Text((KonturLanguage.english ? "For chat · \(s.unit)" : "Für den Chat · \(s.unit)")).fontWeight(.semibold)
                        Text(konturText("Nur Summen aus festen Kategorien. Konten, Händlernamen und Einzelbuchungen bleiben privat.")).muted()
                        Text(brief.text).lineSpacing(4).fixedSize(horizontal:false,vertical:true).padding(18).card()
                        Action(m.copyID=="private-brief" ? konturText("Kopiert"):konturText("Für zwei Minuten lokal kopieren"),"doc.on.doc",.solid){
                            m.copy(brief.text,tag:"private-brief",local:true)
                        }
                    default:
                        if let issue=s.issue {Text(issue).foregroundStyle(skin.signal).fixedSize(horizontal:false,vertical:true)}
                        if mismatch{
                            Text(konturText("Der Stand hat sich geändert. Deine Eingabe wurde nicht automatisch übertragen. Schließe dieses Fenster und prüfe den aktuellen Stand.")).fontWeight(.medium)
                            if s.needsReload {Action(konturText("Jetzt aktualisieren"),"arrow.clockwise",.solid){s.fetch(force:true)}.disabled(s.working)}
                        }else{
                            form.disabled(s.saving)
                        }
                    }
                }.padding(.vertical,4).padding(.horizontal,2).frame(maxWidth:.infinity,alignment:.leading)
            }
        }.font(.system(size:14)).padding(26).frame(width:559,height:590).background { skin.sheetCanvas }
          .foregroundStyle(skin.text).tint(skin.accent).textFieldStyle(.roundedBorder)
          .onAppear{if !initialized {initialize(); initialized=true}}
    }
    @ViewBuilder private var form:some View{
        switch request.kind{
        case .receipt(let page):
            if let library=s.library,!s.companion{ReceiptEditor(report:report,library:library,request:request,page:page)}
        case .inventory(let page):InventoryEditor(report:report,request:request,page:page)
        case .label(let id):
            if let a=report.account(id){
                HStack{BankEmblem(item:a);Text(a.title+" · "+a.currency).fontWeight(.medium)}
                TextField(konturText("Anzeigename"),text:$name)
                MarkPickers(icon:$icon,tint:$tint)
                let count=max(0,report.body.accounts.count-1)
                Picker(konturText("Position in der Kontoliste"),selection:$position){
                    ForEach(0...count,id:\.self){i in Text(String(i+1)).tag(i)}
                }
                Text(konturText("Reihenfolge und Name gelten auch im Web. Die Bankzuordnung bleibt erhalten.")).muted()
                submit(konturText("Anzeige speichern"),.inventory(.presentation(account:id,name:trim(name),icon:icon,color:tint,position:position)),disabled:trim(name).isEmpty || trim(name).count>40)
            }
        case .transaction(let id):
            if let row=report.body.entries.first(where:{$0.id==id}) { transaction(row) }
        case .goal(let i):
            TextField(konturText("Name des Ziels"),text:$name)
            LabeledContent(konturText("Zielbetrag · ")+s.unit){TextField("0,00",text:$value).frame(width:154)}
            LabeledContent(konturText("Bereits zurückgelegt · ")+s.unit){TextField("0,00",text:$saved).frame(width:154)}
            DatePicker(konturText("Zieldatum"),selection:$date,displayedComponents:.date)
            let n=SharedReport.cents(value) ?? 0,have=SharedReport.cents(saved)
            let old=report.body.plan.goals.indices.contains(i) ? report.body.plan.goals[i] : nil
            let asOf=old?.saved==have ? old?.as_of ?? report.revision.day:report.revision.day
            Text(konturText("Eine Änderung des Fortschritts gilt zum heutigen Tag. Es findet keine Überweisung statt.")).muted()
            let item=SharedReport.Saving(currency:s.unit,name:trim(name),due:day(date),asOf:asOf,target:n,saved:have ?? 0)
            submit(konturText("Sparziel speichern"),.goal(index:i,item),disabled:n<=0 || have==nil || trim(name).isEmpty)
        case .budget(let i,_):
            let old=report.body.plan.budgets.indices.contains(i) ? report.body.plan.budgets[i]:nil
            if let old{
                Text(KonturLanguage.category(old.category)).fontWeight(.medium)
                Text(old.month.map{m.month($0,year:true,long:true)} ?? konturText("Jeden Monat")).muted()
                if let carry=old.carry_in {Text(konturText("Vorhandener Übertrag · ")+s.money(carry)).muted()}
            }else{
                chooseLabel
                Picker(konturText("Gültigkeit"),selection:$monthOnly){
                    Text(konturText("Jeden Monat")).tag(false);Text(m.month(report.month,year:true,long:true)).tag(true)
                }
            }
            LabeledContent(konturText("Grundlimit · ")+s.unit){TextField("0,00",text:$value).frame(width:154)}
            let limit=SharedReport.cents(value)
            let b=SharedReport.Budget(currency:s.unit,category:trim(category),limit:limit ?? 0,month:old?.month ?? (monthOnly ? report.month:nil),keeping:old)
            if i<0,let slot=report.budgetIndex(unit:s.unit,category:category,month:b.month) {
                Text(konturText("Für diesen Zeitraum gibt es schon ein Budget.")).foregroundStyle(skin.signal)
                Action(konturText("Bestehendes Budget öffnen"),"pencil",.outline){s.edit(.budget(slot,report.body.plan.budgets[slot].category))}
            }else{
                submit(konturText("Budget speichern"),.budget(index:i,b),disabled:trim(category).isEmpty || limit==nil)
            }
        default:EmptyView()
        }
    }
    @ViewBuilder private func transaction(_ row:SharedReport.Transaction)->some View{
        VStack(alignment:.leading,spacing:10){
            HStack(spacing:12){
                BankEmblem(item:report.account(row.account))
                VStack(alignment:.leading,spacing:4){
                    Text(row.headline).fontWeight(.semibold)
                    Text((report.account(row.account)?.title ?? row.account)+" · "+SharedSession.date(row.date)).muted()
                }
                Spacer()
            }
            Text(s.money(row.amount)).numeric(28)
            Text(row.stateText+" · "+row.typeText+" · "+KonturLanguage.category(row.label)).muted()
        }.padding(16).frame(maxWidth:.infinity,alignment:.leading).card()
        if row.status=="review" {
            Text(konturText("Vor dem Zuordnen Richtung, Datum und Betrag am Original prüfen.")).foregroundStyle(skin.signal)
        }
        if row.editable && !s.companion {
            Picker(konturText("Art"),selection:$choice){
                Text(konturText("Auswählen")).tag("")
                if row.amount<0{Text(konturText("Ausgabe")).tag("purchase")}
                if row.amount>0{Text(konturText("Einnahme")).tag("income");Text(konturText("Erstattung")).tag("refund")}
                Text(konturText("Umbuchung")).tag("transfer")
                Text(konturText("Rückzahlung")).tag("repayment")
                Text(konturText("Sonstiges")).tag("other")
            }.onChange(of:choice){old,next in
                guard initialized, !old.isEmpty,old != next else{return}
                if category==row.category {category=""}
                confirmed=false
            }
            chooseLabel
            let needs=row.evidence || row.status=="review"
            if needs{Toggle(konturText("Am Original geprüft, keine doppelte Buchung"),isOn:$confirmed)}
            if choice=="transfer" || choice=="repayment" {Text(konturText("Diese Buchung zählt nicht als Einnahme oder Konsumausgabe.")).muted(12)}
            submit(konturText("Zuordnung speichern"),.assign(id:row.id,kind:choice,category:trim(category).isEmpty ? nil:trim(category),evidence:needs&&confirmed),
                disabled:choice.isEmpty || (needs && !confirmed) || row.amount==0)
            HStack{
                if row.status=="booked" {Action(konturText("Zur Prüfung"),"flag",.outline){s.save(.hold(id:row.id),from:request)}.disabled(!s.allowed)}
                if row.changed {Action(konturText("Zuordnung zurücksetzen"),"arrow.uturn.backward",.outline){s.save(.reset(id:row.id),from:request)}.disabled(!s.allowed)}
            }
        }else{
            Text(s.companion ? konturText("In der Agentenansicht kannst du nur lesen."):row.status=="pending" ? konturText("Vormerkung. Warte auf die gebuchte Fassung."):konturText("Vor einer Zuordnung müssen Quelle oder Verknüpfung im Web geklärt werden.")).muted()
            Action(konturText("Im Web öffnen"),"safari",.outline){s.openWeb()}
        }
    }
    private var chooseLabel:some View{
        let all=Set(report.body.entries.map(\.category)+report.body.plan.budgets.map(\.category)).filter{!$0.isEmpty}.sorted()
        return VStack(alignment:.leading,spacing:7){
            Text(konturText("Kategorie")).muted()
            HStack{
                TextField(konturText("Eigene Bezeichnung"),text:$category)
                Menu(konturText("Vorhandene")){
                    ForEach(all,id:\.self){key in
                        Button(KonturLanguage.category(key)){category=key}
                    }
                }.frame(width:142)
            }
            if !category.isEmpty, KonturLanguage.category(category) != category {
                Text(konturText("Anzeige · ")+KonturLanguage.category(category)).muted(12)
            }
        }
    }
    private func submit(_ label:String,_ command:WorkspaceChange,disabled:Bool)->some View{
        VStack(alignment:.leading,spacing:10){
            Text(konturText("Änderung für Web und Mac")).muted(12)
            Action(s.saving ? konturText("Wird gespeichert …"):label,"checkmark",.solid){s.save(command,from:request)}
                .disabled(disabled || !s.allowed || !initialized)
        }
    }
    private func initialize(){
        switch request.kind{
        case .transaction(let id):
            guard let row=report.body.entries.first(where:{$0.id==id}) else{return}
            choice=row.status=="booked" ? row.kind:""
            category=row.category=="Uncategorized" || row.category.hasPrefix(konturText("Rückfrage ")) ? "":row.category
        case .label(let id):
            let a=report.account(id);name=a?.title ?? ""
            icon=a?.icon ?? a?.defaultIcon ?? "bank";tint=a?.color ?? a?.defaultColor ?? "slate"
            position=report.body.accounts.firstIndex(where:{$0.id==id}) ?? 0
        case .budget(let i,let cat):
            category=cat
            if i>=0 && i<report.body.plan.budgets.count{value=KonturLanguage.decimal(report.body.plan.budgets[i].limit)}
        case .goal(let i):
            saved="0,00"; date=Calendar.current.date(byAdding:.month,value:6,to:Date()) ?? Date()
            if i>=0 && i<report.body.plan.goals.count{
                let goal=report.body.plan.goals[i];name=goal.name;value=KonturLanguage.decimal(goal.target);saved=KonturLanguage.decimal(goal.saved)
                date=formatter().date(from:goal.due) ?? date
            }
        default:break
        }
    }
    private func trim(_ v:String)->String {v.trimmingCharacters(in:.whitespacesAndNewlines)}
    private func formatter()->DateFormatter{
        let f=DateFormatter();f.locale=Locale(identifier:"en_US_POSIX");f.dateFormat="yyyy-MM-dd";return f
    }
    private func day(_ value:Date)->String {formatter().string(from:value)}
}
