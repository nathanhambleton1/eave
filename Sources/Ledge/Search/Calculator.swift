import Foundation

/// Sums and unit conversions typed into the search.
enum Calculator {
    /// The answer, if this reads as a sum. A bare number doesn't count.
    static func answer(_ text: String) -> String? {
        if let converted = convert(text) { return converted }
        let cleaned = text.lowercased()
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "×", with: "*").replacingOccurrences(of: "÷", with: "/").replacingOccurrences(of: "−", with: "-")
            .replacingOccurrences(of: "**", with: "^")
            .replacingOccurrences(of: "% of ", with: "% * ")
            .trimmingCharacters(in: CharacterSet(charactersIn: "= "))
        guard cleaned.contains(where: \.isNumber) || cleaned.contains("pi") else { return nil }
        var parser = Parser(cleaned)
        guard let value = parser.parse(), parser.operations > 0, value.isFinite else { return nil }
        return format(value)
    }

    static func format(_ value: Double) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.numberStyle = abs(value) >= 1e15 || (value != 0 && abs(value) < 1e-6) ? .scientific : .decimal
        formatter.maximumFractionDigits = 8
        formatter.maximumSignificantDigits = 12
        formatter.usesSignificantDigits = true
        return formatter.string(from: NSNumber(value: value == 0 ? 0 : value)) ?? "\(value)"
    }

    private struct Parser {
        private let text: [Character]
        private var i = 0
        var operations = 0
        private var depth = 0

        init(_ s: String) { text = Array(s.filter { $0 != " " }) }

        mutating func parse() -> Double? {
            guard let value = sum(), i == text.count else { return nil }
            return value.number
        }

        /// A percentage means something different after a plus: 200 + 10% is 220.
        private struct Value { var number: Double; var percent = false }

        private func peek() -> Character? { i < text.count ? text[i] : nil }

        private mutating func sum() -> Value? {
            depth += 1
            defer { depth -= 1 }
            guard depth < 60, var left = product() else { return nil }
            while let op = peek(), op == "+" || op == "-" {
                i += 1
                guard let right = product() else { return nil }
                operations += 1
                let amount = right.percent && !left.percent ? left.number * right.number : right.number
                left = Value(number: op == "+" ? left.number + amount : left.number - amount, percent: left.percent && right.percent)
            }
            return left
        }

        private mutating func product() -> Value? {
            guard var left = sign() else { return nil }
            while let op = peek(), op == "*" || op == "/" || op == "x" || op == "(" {
                if op != "(" { i += 1 }  // 2(3) multiplies too
                guard let right = sign() else { return nil }
                operations += 1
                left = Value(number: op == "/" ? left.number / right.number : left.number * right.number)
            }
            return left
        }

        private mutating func sign() -> Value? {
            var negative = false
            while let c = peek(), c == "-" || c == "+" { if c == "-" { negative.toggle() }; i += 1 }
            guard var value = power() else { return nil }
            if negative { value.number = -value.number }
            return value
        }

        private mutating func power() -> Value? {
            guard var base = postfix() else { return nil }
            if peek() == "^" {
                i += 1
                guard let exponent = sign() else { return nil }
                operations += 1
                base = Value(number: pow(base.number, exponent.number))
            }
            return base
        }

        private mutating func postfix() -> Value? {
            guard var value = atom() else { return nil }
            while let c = peek(), c == "%" || c == "!" {
                i += 1
                operations += 1
                if c == "%" {
                    value = Value(number: value.number / 100, percent: true)
                } else {
                    guard value.number >= 0, value.number <= 170, value.number == value.number.rounded() else { return nil }
                    value = Value(number: (0..<Int(value.number)).reduce(1.0) { $0 * Double($1 + 1) })
                }
            }
            return value
        }

        private mutating func atom() -> Value? {
            guard let c = peek() else { return nil }
            if c == "(" {
                i += 1
                guard let value = sum() else { return nil }
                if peek() == ")" { i += 1 } else if peek() != nil { return nil }  // a missing last bracket is fine
                return value
            }
            if c.isNumber || c == "." {
                var digits = ""
                while let d = peek(), d.isNumber || d == "." { digits.append(d); i += 1 }
                return Double(digits).map { Value(number: $0) }
            }
            var name = ""
            while let l = peek(), l.isLetter, l != "x" || !name.isEmpty { name.append(l); i += 1 }
            switch name {
            case "pi": return Value(number: .pi)
            case "e": return Value(number: M_E)
            default:
                let functions: [String: (Double) -> Double] = [
                    "sqrt": sqrt, "sin": sin, "cos": cos, "tan": tan, "ln": { log($0) }, "log": log10, "abs": { abs($0) }, "round": { $0.rounded() },
                ]
                guard let function = functions[name], peek() == "(", let inside = atom() else { return nil }
                operations += 1
                return Value(number: function(inside.number))
            }
        }
    }

    // MARK: Units

    private static let units: [([String], Dimension)] = [
        (["mm", "millimeter", "millimeters"], UnitLength.millimeters), (["cm", "centimeter", "centimeters"], UnitLength.centimeters),
        (["m", "meter", "meters"], UnitLength.meters), (["km", "kilometer", "kilometers", "kms"], UnitLength.kilometers),
        (["in", "inch", "inches", "\""], UnitLength.inches), (["ft", "foot", "feet", "'"], UnitLength.feet),
        (["yd", "yard", "yards"], UnitLength.yards), (["mi", "mile", "miles"], UnitLength.miles),
        (["mg", "milligram", "milligrams"], UnitMass.milligrams), (["g", "gram", "grams"], UnitMass.grams),
        (["kg", "kilogram", "kilograms", "kgs"], UnitMass.kilograms), (["oz", "ounce", "ounces"], UnitMass.ounces),
        (["lb", "lbs", "pound", "pounds"], UnitMass.pounds),
        (["c", "°c", "celsius"], UnitTemperature.celsius), (["f", "°f", "fahrenheit"], UnitTemperature.fahrenheit), (["k", "kelvin"], UnitTemperature.kelvin),
        (["ml", "milliliter", "milliliters"], UnitVolume.milliliters), (["l", "liter", "liters"], UnitVolume.liters),
        (["tsp", "teaspoon", "teaspoons"], UnitVolume.teaspoons), (["tbsp", "tablespoon", "tablespoons"], UnitVolume.tablespoons),
        (["floz", "fl oz"], UnitVolume.fluidOunces), (["cup", "cups"], UnitVolume.cups), (["gal", "gallon", "gallons"], UnitVolume.gallons),
        (["mph"], UnitSpeed.milesPerHour), (["kph", "kmh", "km/h"], UnitSpeed.kilometersPerHour), (["m/s", "mps"], UnitSpeed.metersPerSecond),
        (["s", "sec", "second", "seconds"], UnitDuration.seconds), (["min", "minute", "minutes"], UnitDuration.minutes), (["h", "hr", "hour", "hours"], UnitDuration.hours),
        (["b", "byte", "bytes"], UnitInformationStorage.bytes), (["kb"], UnitInformationStorage.kilobytes), (["mb"], UnitInformationStorage.megabytes),
        (["gb"], UnitInformationStorage.gigabytes), (["tb"], UnitInformationStorage.terabytes),
        (["j", "joule", "joules"], UnitEnergy.joules), (["cal", "kcal", "calories"], UnitEnergy.kilocalories), (["kwh"], UnitEnergy.kilowattHours),
        (["w", "watt", "watts"], UnitPower.watts), (["kw"], UnitPower.kilowatts), (["hp", "horsepower"], UnitPower.horsepower),
        (["psi"], UnitPressure.poundsForcePerSquareInch), (["bar"], UnitPressure.bars), (["kpa"], UnitPressure.kilopascals),
    ]

    private static func convert(_ text: String) -> String? {
        let pattern = #/^(-?[\d,]*\.?\d+)\s*([a-z°/"' ]+?)\s+(?:to|in|as)\s+([a-z°/"' ]+)$/#
        guard let match = text.lowercased().trimmingCharacters(in: .whitespaces).wholeMatch(of: pattern),
              let amount = Double(match.1.replacingOccurrences(of: ",", with: "")),
              let from = unit(String(match.2)), let to = unit(String(match.3)), type(of: from) == type(of: to) else { return nil }
        let value = Measurement(value: amount, unit: from).converted(to: to).value
        let rounded = abs(value) >= 1 ? (value * 10_000).rounded() / 10_000 : value
        return "\(format(rounded)) \(to.symbol)"
    }

    private static func unit(_ name: String) -> Dimension? {
        let name = name.trimmingCharacters(in: .whitespaces)
        return units.first { $0.0.contains(name) }?.1
    }
}
