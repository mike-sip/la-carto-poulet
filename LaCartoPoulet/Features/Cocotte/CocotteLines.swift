import Foundation

/// Everything Cocotte can say, except what depends on the roulette.
enum CocotteLines {
    static let mutedKey = "cocotteMuted"

    static let hello = "Moi, c'est Cocotte. Touche-moi quand tu ne sais pas où manger."
    static let offer = "Tu ne sais pas où manger ? Je choisis pour toi."
    static let emptyMap = "Rien ici. Même moi, je n'y mettrais pas une patte. Déplace la carte !"

    static func closed(_ hours: OpeningHours, at date: Date) -> String {
        "Chut, ça dort ici. Reviens \(hours.nextOpening(at: date))."
    }

    static func rated(_ stars: Int, isGolden: Bool) -> String {
        let reaction = switch stars {
        case 1: "Sec à ce point ? Bois un grand verre d'eau."
        case 2: "Bof, bof. On trouvera mieux ailleurs."
        case 3: "Un bon poulet. Rien à redire."
        case 4: "Croustillant ! Celui-là, on le garde."
        default: "Cocorico ! On tient un champion."
        }
        return isGolden ? reaction + " Et voilà ton tampon doré !" : reaction
    }

    static func gesture(rated stars: Int) -> CocotteNode.Gesture {
        stars <= 2 ? .grimace : stars == 3 ? .talk : .cheer
    }
}
