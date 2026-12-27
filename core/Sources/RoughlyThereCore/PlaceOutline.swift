import Foundation

/// The circle or rectangle of a place, as the owner drew it. The same wherever in the place the owner is.
public struct PlaceOutline: Codable, Hashable, Sendable {
    public var center: Point
    /// Of the circle, or of the one around the rectangle.
    public var radius: Double
    public var rectangle: Place.Rectangle?

    /// Of the rectangle, in order around it. Empty for a circle.
    public var corners: [Point] {
        guard let rectangle else { return [] }
        let (length, width) = (rectangle.length / 2, rectangle.width / 2)
        let (sine, cosine) = (sin(rectangle.angle * .pi / 180), cos(rectangle.angle * .pi / 180))
        return [(length, width), (length, -width), (-length, -width), (-length, width)].map { along, across in
            center.moved(east: along * sine + across * cosine, north: along * cosine - across * sine)
        }
    }

    var isPlausible: Bool {
        let sizes = [radius, rectangle?.length ?? 1, rectangle?.width ?? 1]
        return center.isPlausible && sizes.allSatisfy((1...100_000).contains)
            && (-360...360).contains(rectangle?.angle ?? 0)
    }
}

extension Place {
    public var outline: PlaceOutline { PlaceOutline(center: center, radius: outerRadius, rectangle: rectangle) }
}
