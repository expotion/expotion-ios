import Foundation

extension GoalsEditorModel {
    // All amounts are in hundredths. Fat is quantized to multiples of 0.04 g
    // so the remaining energy is exactly divisible by 4 kcal/g.
    struct MacroAllocation {
        let protein: Int
        let fat: Int
        let carbs: Int

        init?(budget: Int, minimum: Int, p: Int, f: Int, c: Int, keeping: Field?, weight: Double?) {
            guard budget > 0, budget >= minimum * 4 else { return nil }
            let energy = 4 * p + 9 * f + 4 * c
            // With no measurement retain the existing distribution, or use 30/25/45.
            let proteinShare = energy > 0 ? Double(4 * p) / Double(energy) : 0.30
            let fatShare = energy > 0 ? Double(9 * f) / Double(energy) : 0.25
            let carbShare = energy > 0 ? Double(4 * c) / Double(energy) : 0.45
            let available = budget - minimum * 4
            let desiredProtein = max(minimum, Int(Double(budget) * proteinShare / 4))
            switch keeping {
            case .fat:
                fat = min(f, available / 9) / 4 * 4
                protein = min(max(p, minimum), (budget - 9 * fat) / 4)
            case .carbs:
                let other = budget - min(c * 4, available)
                fat = min(f, (other - minimum * 4) / 9) / 4 * 4
                protein = (other - 9 * fat) / 4
            case .protein:
                protein = min(max(p, minimum), budget / 4)
                fat = min(f, (budget - protein * 4) / 9) / 4 * 4
            default:
                if let kg = weight, (30...300).contains(kg) {
                    // Start at 1.5 g/kg and 0.9 g/kg. If needed, lower fat to
                    // 0.8 first, then scale both to fit the chosen energy budget.
                    let desired = Int((kg * 150).rounded())
                    let lowerFat = Int(ceil(kg * 80 / 4 - 1e-8)) * 4
                    let cost = desired * 4 + lowerFat * 9
                    if cost <= budget {
                        protein = desired
                        fat = min(Int((kg * 90 / 4).rounded()), (budget - 4 * protein) / 36) * 4
                    } else {
                        let scaled = Int((Double(lowerFat) * Double(budget) / Double(cost) / 4).rounded())
                        fat = min(available / 36, scaled) * 4
                        protein = (budget - 9 * fat) / 4
                    }
                } else {
                    protein = min(desiredProtein, budget / 4)
                    let remaining = budget - protein * 4
                    let ratio = fatShare + carbShare > 0 ? fatShare / (fatShare + carbShare) : 0
                    fat = min(remaining / 36, Int((Double(remaining) * ratio / 36).rounded())) * 4
                }
            }
            carbs = (budget - 4 * protein - 9 * fat) / 4
        }
    }
}
