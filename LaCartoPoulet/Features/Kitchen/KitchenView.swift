import SwiftUI

/// "Cocotte en cuisine": weight and way of cooking, then a timer that calls when to baste.
struct KitchenView: View {
    @State private var kitchen = Kitchen()
    @State private var confirmsStop = false
    @State private var isStarting = false
    @AppStorage("chickenGrams") private var grams = 1500
    @AppStorage("chickenCooking") private var cooking = Cooking.oven

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let timer = kitchen.timer {
                    TimelineView(.explicit([timer.start] + timer.bastings + [timer.end])) { _ in
                        VStack(alignment: .leading, spacing: 16) { running(timer) }
                    }
                } else { setup }
            }
            .foregroundStyle(Color("Ink"))
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color("Feather"))
        .navigationTitle("Cocotte en cuisine")
        .navigationBarTitleDisplayMode(.inline)
        .task { await kitchen.checkSilence() }
        .confirmationDialog("Arrêter la cuisson ?", isPresented: $confirmsStop, titleVisibility: .visible) {
            Button("Arrêter le minuteur", role: .destructive) { Task { await kitchen.stop() } }
        }
    }

    @ViewBuilder private var setup: some View {
        CocotteSays(text: "Un poulet maison ? Je ne regarde pas, mais je surveille l'heure.")
        Stepper(value: $grams, in: 800...3000, step: 100) {
            Text("Poids : \((Double(grams) / 1000).formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "fr_FR")))) kg")
        }
        ForEach(Cooking.allCases) { way in
            let isOn = way == cooking
            Button { cooking = way } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(way.rawValue).font(.body.weight(.semibold))
                        Text(way.setting).font(.subheadline).foregroundStyle(Color("InkSoft"))
                    }
                    Spacer(minLength: 0)
                    if isOn { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color("Comb")).accessibilityHidden(true) }
                }
                .multilineTextAlignment(.leading)
                .padding(12)
                .frame(minHeight: 44)
                .overlay { RoundedRectangle(cornerRadius: 12).stroke(Color(isOn ? "Comb" : "Ink"), lineWidth: 2) }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isOn ? .isSelected : [])
        }
        Text("Environ \(Self.duration(cooking.minutes(grams: grams)))").font(.headline)
        Button("Au four !") {
            isStarting = true
            Task { await kitchen.start(cooking, grams: grams); isStarting = false }
        }
        .buttonStyle(PrimaryButtonStyle(isWorking: isStarting))
        .disabled(isStarting)
        safety
    }

    @ViewBuilder private func running(_ timer: CookingTimer) -> some View {
        let now = Date.now
        if now < timer.end {
            CocotteSays(text: timer.bastings.contains { $0 > now } ? "Ça sent bon. Je t'appelle pour l'arroser." : "On n'ouvre plus le four, ça croustille.")
            Text(timerInterval: timer.start...timer.end, countsDown: true)
                .font(.display(52, relativeTo: .largeTitle))
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .frame(maxWidth: .infinity)
            if let next = timer.bastings.first(where: { $0 > now }) {
                Text("Prochain arrosage à \(next.formatted(date: .omitted, time: .shortened))")
            }
            Text("Fin vers \(timer.end.formatted(date: .omitted, time: .shortened)). \(timer.cooking.setting).").font(.subheadline)
            if kitchen.isSilent {
                Text("Les notifications sont coupées : je ne pourrai pas t'appeler. Active-les dans Réglages.")
                    .font(.subheadline).foregroundStyle(Color("Comb"))
            }
            safety
            Button("Arrêter") { confirmsStop = true }.foregroundStyle(Color("Comb")).buttonStyle(LinkButtonStyle())
        } else {
            CocotteSays(text: "Cocorico, c'est l'heure ! Vérifie la température avant de servir.", gesture: .cheer)
            safety
            Button("À table !") { Task { await kitchen.stop() } }.buttonStyle(PrimaryButtonStyle())
        }
    }

    private var safety: some View {
        Text("Chaque four est différent : le poulet est cuit à 74 °C au plus épais de la cuisse, quand le jus est clair.")
            .font(.subheadline)
            .foregroundStyle(Color("InkSoft"))
    }

    static func duration(_ minutes: Int) -> String {
        minutes < 60 ? "\(minutes) min" : minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(String(format: "%02d", minutes % 60))"
    }
}
