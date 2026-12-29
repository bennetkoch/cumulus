import SwiftUI
import KonturCore

struct SharedPlanning:View{
    @EnvironmentObject var s:SharedSession
    @EnvironmentObject var m:Workspace
    @Environment(\.konturPalette) var skin
    let r:SharedReport
    private var currency:SharedReport.Figures? {r.body.summary.currencies[s.unit]}
    var body:some View {
        HStack(alignment:.top,spacing:32){
            VStack(alignment:.leading,spacing:24){
                limits
                goals
                recurring
            }.frame(maxWidth:.infinity,alignment:.leading)
            VStack(alignment:.leading,spacing:20){
                VStack(alignment:.leading,spacing:15){
                    Text(konturText("Nächste 30 Tage")).subheading()
                    if let x=currency?.forecast["30"]{
                        Text(konturText("Bis ")+SharedSession.date(x.through)).muted()
                        line(konturText("Geplante Eingänge"),x.inflows)
                        line(konturText("Geplante Ausgänge"),x.outflows)
                        Rule()
                        if let end=x.closing {
                            Text(konturText("Prognose zum Stichtag")).muted()
                            Text(s.money(end)).numeric(25)
                        } else{
                            Text(konturText("Für einen Endstand fehlen bestätigte Salden.")).foregroundStyle(skin.signal)
                        }
                    }else{Text(konturText("Keine belastbare Vorschau.")).muted()}
                }.padding(21).card()
                Text(konturText("Belege")).subheading()
                Text((KonturLanguage.english ? "\(r.body.receipts.documents) recorded · \(r.body.receipts.open) outstanding" : "\(r.body.receipts.documents) erfasst · \(r.body.receipts.open) noch offen")).muted()
                Text(konturText("Belege, Terminserien und Regeln bearbeitest du im selben Finanzsystem im Web.")).muted().fixedSize(horizontal:false,vertical:true)
                Action(konturText("Im Web bearbeiten"),"safari",.outline){s.openWeb()}
            }.frame(width:320,alignment:.leading)
        }
    }
    private func line(_ title:String,_ n:Int)->some View{
        HStack{Text(title).muted();Spacer();Text(s.money(n)).numeric()}
    }
    private var limits:some View {
        let all=r.body.plan.budgets
        let indexes=all.indices.filter{all[$0].currency==s.unit}
        return VStack(alignment:.leading,spacing:13){
            HStack{
                Text("Budgets").subheading();Text(m.month(r.month,year:true,long:true)).muted();Spacer()
                if !s.companion {Action("Budget","plus",.outline){s.edit(.budget(-1,""))}.disabled(!s.allowed)}
            }
            if indexes.isEmpty {
                Text(konturText("Noch kein Budget in ")+s.unit+konturText(". Wähle eine Kategorie aus deinen Buchungen für das erste Limit.")).muted()
            }
            ForEach(indexes,id:\.self){i in
                let b=all[i]
                let key=b.category.folding(options:.caseInsensitive,locale:Locale(identifier:"de_DE"))
                let current=currency?.budgets.first{$0.category.folding(options:.caseInsensitive,locale:Locale(identifier:"de_DE"))==key}
                let overridden=b.month==nil && all.contains{$0.month==r.month && $0.currency==s.unit && $0.category.lowercased()==b.category.lowercased()}
                let active=(b.month==nil||b.month==r.month) && !overridden
                VStack(alignment:.leading,spacing:7){
                    HStack(spacing:12){
                        Glyph(group:SharedReport.bucket(b.category))
                        VStack(alignment:.leading,spacing:4){
                            Text(KonturLanguage.category(b.category)).fontWeight(.medium)
                            Text(b.month.map{m.month($0,year:true,long:true)} ?? (overridden ? konturText("Standard · diesen Monat ausgesetzt"):konturText("Jeden Monat"))).muted(12)
                        }
                        Spacer()
                        if active,let current{
                            Text(s.money(current.spent)+" / "+s.money(current.limit)).numeric()
                        }else{Text(s.money(b.limit)).numeric()}
                        if !s.companion {Action("","pencil",.normal){s.edit(.budget(i,b.category))}.disabled(!s.allowed).accessibilityLabel(konturText("Budget ändern"))}
                    }
                    if active,let current {
                        bar(current.spent,current.limit,over:current.remaining<0)
                        HStack{
                            Button(konturText("Buchungen anzeigen")){s.browse(.spending,category:b.category,inMonth:r.month)}.buttonStyle(.plain).foregroundStyle(skin.accent)
                            Spacer()
                            Text(s.money(abs(current.remaining))+(current.remaining<0 ? konturText(" über Limit"):konturText(" übrig"))).foregroundStyle(current.remaining<0 ? skin.signal:skin.quiet)
                        }.font(.system(size:12))
                    }
                }
                Rule()
            }
        }
    }
    private var goals:some View {
        let all=r.body.plan.goals,ids=all.indices.filter{all[$0].currency==s.unit}
        return VStack(alignment:.leading,spacing:13){
            HStack{Text(konturText("Sparziele")).subheading();Spacer()
                if !s.companion {Action(konturText("Ziel"),"plus",.outline){s.edit(.goal(-1))}.disabled(!s.allowed)}
            }
            if ids.isEmpty {Text(konturText("Kein Sparziel in ")+s.unit+".").muted()}
            ForEach(ids,id:\.self){i in
                let goal=all[i]
                VStack(alignment:.leading,spacing:9){
                    HStack{
                        Text(goal.name).fontWeight(.medium)
                        Spacer()
                        Text(s.money(goal.saved)+" / "+s.money(goal.target)).numeric()
                        if !s.companion{Action("","pencil",.normal){s.edit(.goal(i))}.disabled(!s.allowed).accessibilityLabel(konturText("Sparziel ändern"))}
                    }
                    bar(goal.saved,goal.target,over:false)
                    HStack{Text(konturText("Bis ")+SharedSession.date(goal.due));Spacer()
                        Text(goal.saved>=goal.target ? konturText("Ziel erreicht"):s.money(goal.target-goal.saved)+konturText(" fehlen"))
                    }.muted(12)
                }
                Rule()
            }
        }
    }
    private var recurring:some View {
        let all=r.body.plan.recurring.filter{r.account($0.account)?.currency==s.unit}
        return VStack(alignment:.leading,spacing:11){
            Text(konturText("Eingetragene Termine")).subheading()
            if all.isEmpty{Text(konturText("Noch keine Terminserie in ")+s.unit+".").muted()}
            ForEach(Array(all.enumerated()),id:\.offset){ _,a in
                HStack{
                    VStack(alignment:.leading,spacing:4){
                        Text(a.name).fontWeight(.medium)
                        Text((r.account(a.account)?.title ?? a.account)+konturText(" · ab ")+SharedSession.date(a.next)).muted(12)
                    }
                    Spacer()
                    Text(s.money(a.amount)).numeric()
                }
                Rule()
            }
        }
    }
    private func bar(_ n:Int,_ total:Int,over:Bool)->some View{
        GeometryReader{ g in
            Capsule().fill(skin.edge).overlay(alignment:.leading){
                Capsule().fill(over ? skin.signal:skin.accent).frame(width:g.size.width*min(1,max(0,Double(n)/Double(max(total,1)))))
            }
        }.frame(height:5)
    }
}
