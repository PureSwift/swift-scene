// Navigation meshes are made, and paths found on them, as Recast and Detour do: this is an altered version, in Swift, of
// parts of Recast Navigation (https://github.com/recastnavigation/recastnavigation).
//
// Copyright (c) 2009-2010 Mikko Mononen memon@inside.org
//
// This software is provided 'as-is', without any express or implied warranty. In no event will the authors be held liable
// for any damages arising from the use of this software. Permission is granted to anyone to use this software for any
// purpose, including commercial applications, and to alter it and redistribute it freely, subject to the following
// restrictions:
// 1. The origin of this software must not be misrepresented; you must not claim that you wrote the original software. If you
//    use this software in a product, an acknowledgment in the product documentation would be appreciated but is not required.
// 2. Altered source versions must be plainly marked as such, and must not be misrepresented as being the original software.
// 3. This notice may not be removed or altered from any source distribution.

/// How a navigation mesh is made from a surface. Lengths are in the surface's units.
package struct NavigationMeshSettings: Equatable, Sendable {

    /// How the floor is cut into regions.
    package enum Partition: Sendable {
        case watershed
        case monotone
        case layers
    }

    package var cellSize: Float
    package var cellHeight: Float
    /// In radians.
    package var walkableSlope: Float
    package var height: Float
    package var climb: Float
    package var radius: Float
    package var maximumEdgeLength: Float = 10
    package var maximumSimplificationError: Float = 0.1
    package var minimumRegionCells = 0
    package var mergedRegionCells = 0
    package var detailSampleDistance: Float = 1
    package var detailMaximumError: Float = 10
    package var maximumVertices = 6
    package var partition = Partition.watershed

    package init(cellSize: Float, cellHeight: Float, walkableSlope: Float, height: Float, climb: Float, radius: Float) {
        self.cellSize = cellSize
        self.cellHeight = cellHeight
        self.walkableSlope = walkableSlope
        self.height = height
        self.climb = climb
        self.radius = radius
    }

    var walkableHeight: Int { Int((height / cellHeight).rounded(.up)) }
    var walkableClimb: Int { Int((climb / cellHeight).rounded(.down)) }
    var walkableRadius: Int { Int((radius / cellSize).rounded(.up)) }
}

/// The floors of a surface that can be walked on, in columns of cells.
struct NavigationFloors {

    /// A floor of one cell.
    struct Floor {
        /// How high it is, in cells.
        var y: Int
        /// The headroom over it.
        var room: Int
        /// The floor that can be walked to on each side: -x, +z, +x, -z; -1 for none.
        var next: (Int, Int, Int, Int) = (-1, -1, -1, -1)
        var area: UInt8 = Self.walkable
        var region = 0

        static let walkable: UInt8 = 63

        func neighbor(_ side: Int) -> Int {
            switch side & 3 {
            case 0: next.0
            case 1: next.1
            case 2: next.2
            default: next.3
            }
        }
    }

    static let sideX = [-1, 0, 1, 0]
    static let sideZ = [0, 1, 0, -1]
    private static let farUp = 0xffff

    let width: Int
    let depth: Int
    let origin: SIMD3<Float>
    /// Where each column's floors start in `floors`, with the end of the last.
    private(set) var starts: [Int]
    var floors: [Floor]

    func column(_ x: Int, _ z: Int) -> Range<Int> { starts[z * width + x] ..< starts[z * width + x + 1] }

    /// What's solid in a column, from bottom to top.
    private struct Solid {
        var bottom: Int
        var top: Int
        var isWalkable: Bool
    }

    init(indices: [UInt32], vertices: [SIMD3<Float>], isWalkable: [Bool], settings: NavigationMeshSettings) {
        var low = vertices[Int(indices[0])], high = low
        for index in indices {
            low = simdMin(low, vertices[Int(index)])
            high = simdMax(high, vertices[Int(index)])
        }
        origin = low
        let size = settings.cellSize, height = settings.cellHeight
        let width = max(Int((high.x - low.x) / size + 0.5), 1), depth = max(Int((high.z - low.z) / size + 0.5), 1)
        self.width = width
        self.depth = depth
        var columns = [[Solid]](repeating: [], count: width * depth)
        let climb = settings.walkableClimb

        func add(_ solid: Solid, to column: Int) {
            var new = solid, at = 0
            while at < columns[column].count {
                let old = columns[column][at]
                if old.bottom > new.top { break }
                if old.top < new.bottom {
                    at += 1
                    continue
                }
                new.bottom = min(new.bottom, old.bottom)
                new.top = max(new.top, old.top)
                if abs(new.top - old.top) <= climb { new.isWalkable = new.isWalkable || old.isWalkable }
                columns[column].remove(at: at)
            }
            columns[column].insert(new, at: at)
        }

        // A strip at a time along z and then x, what's left of the triangle going on to the next: in the same steps as
        // Recast, as a slope's heights are often a whole number of cells but for rounding.
        let perSize = 1 / size, perHeight = 1 / height
        for triangle in 0 ..< indices.count / 3 {
            let corners = (0..<3).map { vertices[Int(indices[triangle * 3 + $0])] }
            let nearest = simdMin(simdMin(corners[0], corners[1]), corners[2]), farthest = simdMax(simdMax(corners[0], corners[1]), corners[2])
            let firstZ = min(max(Int((nearest.z - low.z) * perSize), -1), depth - 1), lastZ = min(max(Int((farthest.z - low.z) * perSize), 0), depth - 1)
            var rest = corners
            for z in firstZ...lastZ {
                let row: [SIMD3<Float>]
                (row, rest) = Self.divide(rest, axis: 2, at: low.z + Float(z) * size + size)
                guard row.count >= 3, z >= 0 else { continue }
                var from = row[0].x, to = row[0].x
                for point in row {
                    from = min(from, point.x)
                    to = max(to, point.x)
                }
                let firstX = min(max(Int((from - low.x) * perSize), -1), width - 1), lastX = min(max(Int((to - low.x) * perSize), 0), width - 1)
                var across = row
                for x in firstX...lastX {
                    let cell: [SIMD3<Float>]
                    (cell, across) = Self.divide(across, axis: 0, at: low.x + Float(x) * size + size)
                    guard cell.count >= 3, x >= 0 else { continue }
                    var bottom = cell[0].y, top = cell[0].y
                    for point in cell {
                        bottom = min(bottom, point.y)
                        top = max(top, point.y)
                    }
                    bottom = max(bottom - low.y, 0)
                    top -= low.y
                    let lowest = Int((bottom * perHeight).rounded(.down))
                    add(Solid(bottom: lowest, top: max(Int((top * perHeight).rounded(.up)), lowest + 1), isWalkable: isWalkable[triangle]), to: z * width + x)
                }
            }
        }

        // What can be stepped up onto is walkable if what's below it is.
        for column in columns.indices {
            var below: Solid?
            for at in columns[column].indices {
                let solid = columns[column][at]
                if !solid.isWalkable, let below, below.isWalkable, abs(solid.top - below.top) <= climb { columns[column][at].isWalkable = true }
                below = solid
            }
        }
        // An edge with too far to fall beside it isn't, nor is one too steep.
        let headroom = settings.walkableHeight
        var ledges: [(column: Int, at: Int)] = []
        for z in 0..<depth {
            for x in 0..<width {
                let column = columns[z * width + x]
                for at in column.indices where column[at].isWalkable {
                    let bottom = column[at].top, top = at + 1 < column.count ? column[at + 1].bottom : Self.farUp
                    var drop = Self.farUp, lowest = bottom, highest = bottom
                    for side in 0..<4 {
                        let nextX = x + Self.sideX[side], nextZ = z + Self.sideZ[side]
                        guard nextX >= 0, nextZ >= 0, nextX < width, nextZ < depth else {
                            drop = min(drop, -climb - bottom)
                            continue
                        }
                        let beside = columns[nextZ * width + nextX]
                        if min(top, beside.first?.bottom ?? Self.farUp) - max(bottom, -climb) > headroom { drop = min(drop, -climb - bottom) }
                        for other in beside.indices {
                            let floor = beside[other].top, ceiling = other + 1 < beside.count ? beside[other + 1].bottom : Self.farUp
                            guard min(top, ceiling) - max(bottom, floor) > headroom else { continue }
                            drop = min(drop, floor - bottom)
                            if abs(floor - bottom) <= climb {
                                lowest = min(lowest, floor)
                                highest = max(highest, floor)
                            }
                        }
                    }
                    if drop < -climb || highest - lowest > climb { ledges.append((z * width + x, at)) }
                }
            }
        }
        for ledge in ledges { columns[ledge.column][ledge.at].isWalkable = false }

        // What's left that there's room to stand on.
        var starts = [0], floors: [Floor] = []
        starts.reserveCapacity(columns.count + 1)
        for column in columns {
            for at in column.indices where column[at].isWalkable {
                let top = at + 1 < column.count ? column[at + 1].bottom : Self.farUp
                guard top - column[at].top >= headroom else { continue }
                floors.append(Floor(y: column[at].top, room: top - column[at].top))
            }
            starts.append(floors.count)
        }
        self.starts = starts
        self.floors = floors
        for z in 0..<depth {
            for x in 0..<width {
                for at in column(x, z) {
                    let floor = floors[at]
                    func beside(_ side: Int) -> Int {
                        let nextX = x + Self.sideX[side], nextZ = z + Self.sideZ[side]
                        guard nextX >= 0, nextZ >= 0, nextX < width, nextZ < depth else { return -1 }
                        for other in column(nextX, nextZ) {
                            let bottom = max(floor.y, floors[other].y), top = min(floor.y + floor.room, floors[other].y + floors[other].room)
                            if top - bottom >= headroom, abs(floors[other].y - floor.y) <= climb { return other }
                        }
                        return -1
                    }
                    self.floors[at].next = (beside(0), beside(1), beside(2), beside(3))
                }
            }
        }
        erode(by: settings.walkableRadius)
    }

    /// A polygon's parts before and beyond a plane across an axis. What's on the plane is in both.
    private static func divide(_ points: [SIMD3<Float>], axis: Int, at plane: Float) -> ([SIMD3<Float>], [SIMD3<Float>]) {
        var before: [SIMD3<Float>] = [], beyond: [SIMD3<Float>] = []
        guard var last = points.last else { return (before, beyond) }
        var lastOffset = plane - last[axis]
        for point in points {
            let offset = plane - point[axis]
            if (offset >= 0) != (lastOffset >= 0) {
                let crossing = last + (point - last) * (lastOffset / (lastOffset - offset))
                before.append(crossing)
                beyond.append(crossing)
                // One on the plane is its own crossing.
                if offset > 0 { before.append(point) } else if offset < 0 { beyond.append(point) }
            } else {
                if offset >= 0 { before.append(point) }
                if offset <= 0 { beyond.append(point) }
            }
            last = point
            lastOffset = offset
        }
        return (before, beyond)
    }

    private func sweep(_ distances: inout [Int]) {
        // Steps of 2 across and 3 to the corner, from one corner and then from the other.
        func take(_ at: Int, _ side: Int, _ then: Int) {
            let next = floors[at].neighbor(side)
            guard next >= 0 else { return }
            distances[at] = min(distances[at], distances[next] + 2)
            let corner = floors[next].neighbor(then)
            if corner >= 0 { distances[at] = min(distances[at], distances[corner] + 3) }
        }
        for at in floors.indices {
            take(at, 0, 3)
            take(at, 3, 2)
        }
        for z in stride(from: depth - 1, through: 0, by: -1) {
            for x in stride(from: width - 1, through: 0, by: -1) {
                for at in column(x, z) {
                    take(at, 2, 1)
                    take(at, 1, 0)
                }
            }
        }
    }

    /// Takes floor nearer an edge than a radius away.
    private mutating func erode(by radius: Int) {
        var distances = floors.map { floor in (0..<4).allSatisfy { floor.neighbor($0) >= 0 } ? 0xff : 0 }
        sweep(&distances)
        for at in floors.indices where distances[at] < radius * 2 { floors[at].area = 0 }
    }

    // MARK: Regions

    /// How far each floor is from an edge, and the farthest.
    private func distances() -> (field: [Int], farthest: Int) {
        var field = floors.map { floor in
            (0..<4).allSatisfy { floor.neighbor($0) >= 0 && floors[floor.neighbor($0)].area == floor.area } ? 0xffff : 0
        }
        sweep(&field)
        let farthest = field.max() ?? 0
        var blurred = field
        for at in floors.indices where field[at] > 2 {
            var sum = field[at]
            for side in 0..<4 {
                let next = floors[at].neighbor(side)
                guard next >= 0 else {
                    sum += field[at] * 2
                    continue
                }
                let corner = floors[next].neighbor(side + 1)
                sum += field[next] + (corner >= 0 ? field[corner] : field[at])
            }
            blurred[at] = (sum + 5) / 9
        }
        return (blurred, farthest)
    }

    /// Gives each floor a region, and gives how many there are.
    mutating func makeRegions(_ settings: NavigationMeshSettings) -> Int {
        var regions = [Int](repeating: 0, count: floors.count)
        let count: Int
        switch settings.partition {
        case .watershed:
            count = watershed(&regions)
        case .monotone, .layers:
            count = monotone(&regions)
        }
        let kept = settings.partition == .layers
            ? mergeLayers(&regions, count: count, minimum: settings.minimumRegionCells)
            : mergeRegions(&regions, count: count, minimum: settings.minimumRegionCells, merged: settings.mergedRegionCells)
        for at in floors.indices { floors[at].region = regions[at] }
        return kept
    }

    /// Fills the floor from its middles, as water would.
    private func watershed(_ regions: inout [Int]) -> Int {
        let (field, farthest) = distances()
        var steps = [Int](repeating: 0, count: floors.count), next = 1
        var level = (farthest + 1) & ~1, turn = -1
        var stacks = [[Int]](repeating: [], count: 8)

        func expand(_ stack: inout [Int], rounds: Int, level: Int) {
            var round = 0
            while !stack.isEmpty {
                var failed = 0, reached: [(at: Int, region: Int, steps: Int)] = []
                for index in stack.indices {
                    let at = stack[index]
                    guard at >= 0 else {
                        failed += 1
                        continue
                    }
                    var region = regions[at], nearest = 0xffff
                    for side in 0..<4 {
                        let other = floors[at].neighbor(side)
                        guard other >= 0, floors[other].area == floors[at].area, regions[other] > 0, steps[other] + 2 < nearest else { continue }
                        region = regions[other]
                        nearest = steps[other] + 2
                    }
                    if region != 0 {
                        stack[index] = -1
                        reached.append((at, region, nearest))
                    } else {
                        failed += 1
                    }
                }
                for new in reached {
                    regions[new.at] = new.region
                    steps[new.at] = new.steps
                }
                if failed == stack.count { break }
                if level > 0 {
                    round += 1
                    if round >= rounds { break }
                }
            }
        }

        func flood(_ start: Int, level: Int, region: Int) -> Bool {
            let floor = max(level - 2, 0)
            var stack = [start], count = 0
            regions[start] = region
            steps[start] = 0
            while let at = stack.popLast() {
                var meetsAnother = false
                for side in 0..<4 where !meetsAnother {
                    let other = floors[at].neighbor(side)
                    guard other >= 0, floors[other].area == floors[at].area else { continue }
                    if regions[other] != 0, regions[other] != region {
                        meetsAnother = true
                        break
                    }
                    let corner = floors[other].neighbor(side + 1)
                    if corner >= 0, floors[corner].area == floors[at].area, regions[corner] != 0, regions[corner] != region { meetsAnother = true }
                }
                if meetsAnother {
                    regions[at] = 0
                    continue
                }
                count += 1
                for side in 0..<4 {
                    let other = floors[at].neighbor(side)
                    guard other >= 0, floors[other].area == floors[at].area, field[other] >= floor, regions[other] == 0 else { continue }
                    regions[other] = region
                    steps[other] = 0
                    stack.append(other)
                }
            }
            return count > 0
        }

        while level > 0 {
            level = max(level - 2, 0)
            turn = (turn + 1) & 7
            if turn == 0 {
                for index in stacks.indices { stacks[index].removeAll(keepingCapacity: true) }
                for at in floors.indices where floors[at].area != 0 && regions[at] == 0 {
                    let stack = level >> 1 - field[at] >> 1
                    if stack < 8 { stacks[max(stack, 0)].append(at) }
                }
            } else {
                for at in stacks[turn - 1] where at >= 0 && regions[at] == 0 { stacks[turn].append(at) }
            }
            for index in stacks[turn].indices where stacks[turn][index] >= 0 && regions[stacks[turn][index]] != 0 { stacks[turn][index] = -1 }
            expand(&stacks[turn], rounds: 8, level: level)
            for at in stacks[turn] where at >= 0 && regions[at] == 0 {
                if flood(at, level: level, region: next) { next += 1 }
            }
        }
        var rest = floors.indices.filter { floors[$0].area != 0 && regions[$0] == 0 }
        expand(&rest, rounds: 64, level: 0)
        return next
    }

    /// Cuts the floor into runs of rows, each wholly beside the next.
    private func monotone(_ regions: inout [Int]) -> Int {
        struct Run {
            var id = 0
            var samples = 0
            var before = 0
        }
        var next = 1
        for z in 0..<depth {
            var runs = [Run()], shared = [Int](repeating: 0, count: next + 1)
            for x in 0..<width {
                for at in column(x, z) where floors[at].area != 0 {
                    var run = 0
                    let left = floors[at].neighbor(0)
                    if left >= 0, floors[left].area == floors[at].area { run = regions[left] }
                    if run == 0 {
                        run = runs.count
                        runs.append(Run())
                    }
                    let above = floors[at].neighbor(3)
                    if above >= 0, regions[above] != 0, floors[above].area == floors[at].area {
                        let region = regions[above]
                        if runs[run].before == 0 || runs[run].before == region {
                            runs[run].before = region
                            runs[run].samples += 1
                            shared[region] += 1
                        } else {
                            runs[run].before = -1
                        }
                    }
                    regions[at] = run
                }
            }
            for index in runs.indices.dropFirst() {
                if runs[index].before > 0, shared[runs[index].before] == runs[index].samples {
                    runs[index].id = runs[index].before
                } else {
                    runs[index].id = next
                    next += 1
                }
            }
            for x in 0..<width {
                for at in column(x, z) where regions[at] > 0 && floors[at].area != 0 { regions[at] = runs[regions[at]].id }
            }
        }
        return next
    }

    private struct Region {
        var id: Int
        var cells = 0
        var area: UInt8 = 0
        var isVisited = false
        /// Whether it's above or below itself.
        var overlaps = false
        /// What's beside it, in turn around it: 0 for nothing.
        var connections: [Int] = []
        /// What's above or below it.
        var stacked: [Int] = []

        mutating func closeUp() {
            var index = 0
            while index < connections.count, connections.count > 1 {
                if connections[index] == connections[(index + 1) % connections.count] { connections.remove(at: index) } else { index += 1 }
            }
        }

        func canJoin(_ other: Region) -> Bool {
            area == other.area && connections.count(where: { $0 == other.id }) <= 1 && !stacked.contains(other.id)
        }

        mutating func join(_ other: inout Region) -> Bool {
            guard let at = connections.firstIndex(of: other.id), let from = other.connections.firstIndex(of: id) else { return false }
            let own = connections
            connections = (0 ..< own.count - 1).map { own[(at + 1 + $0) % own.count] }
                + (0 ..< other.connections.count - 1).map { other.connections[(from + 1 + $0) % other.connections.count] }
            closeUp()
            for region in other.stacked where !stacked.contains(region) { stacked.append(region) }
            cells += other.cells
            other.cells = 0
            other.connections = []
            return true
        }
    }

    /// The regions around one, from an edge of it.
    private func regionsAround(_ start: Int, side first: Int, _ regions: [Int]) -> [Int] {
        var at = start, side = first
        func beyond() -> Int {
            let next = floors[at].neighbor(side)
            return next >= 0 ? regions[next] : 0
        }
        var current = beyond(), result = [current]
        for _ in 0..<40_000 {
            let other = beyond()
            if other != regions[at] {
                if other != current {
                    current = other
                    result.append(other)
                }
                side = (side + 1) & 3
            } else {
                at = floors[at].neighbor(side)
                side = (side + 3) & 3
            }
            if at == start, side == first { break }
        }
        return result
    }

    private static func renumber(_ found: inout [Region], _ regions: inout [Int]) -> Int {
        var ids = [Int: Int]()
        for index in found.indices where found[index].id != 0 {
            let id = found[index].id
            if ids[id] == nil { ids[id] = ids.count + 1 }
            found[index].id = ids[id] ?? 0
        }
        for at in regions.indices { regions[at] = found[regions[at]].id }
        return ids.count
    }

    /// Drops regions with too few cells, and joins small ones to those beside them.
    private func mergeRegions(_ regions: inout [Int], count: Int, minimum: Int, merged: Int) -> Int {
        var found = (0..<count).map { Region(id: $0) }
        for z in 0..<depth {
            for x in 0..<width {
                for at in column(x, z) where regions[at] != 0 {
                    let region = regions[at]
                    found[region].cells += 1
                    for other in column(x, z) where other != at && regions[other] != 0 {
                        if regions[other] == region { found[region].overlaps = true }
                        if !found[region].stacked.contains(regions[other]) { found[region].stacked.append(regions[other]) }
                    }
                    guard found[region].connections.isEmpty else { continue }
                    found[region].area = floors[at].area
                    if let side = (0..<4).first(where: { side in
                        let next = floors[at].neighbor(side)
                        return (next >= 0 ? regions[next] : 0) != region
                    }) {
                        found[region].connections = regionsAround(at, side: side, regions)
                        found[region].closeUp()
                    }
                }
            }
        }
        for start in found.indices where found[start].id != 0 && found[start].cells > 0 && !found[start].isVisited {
            var stack = [start], together: [Int] = [], cells = 0
            found[start].isVisited = true
            while let region = stack.popLast() {
                cells += found[region].cells
                together.append(region)
                for next in found[region].connections where next != 0 && !found[next].isVisited {
                    found[next].isVisited = true
                    stack.append(next)
                }
            }
            if cells < minimum {
                for region in together {
                    found[region].cells = 0
                    found[region].id = 0
                }
            }
        }
        var hasMerged = true
        while hasMerged {
            hasMerged = false
            for index in found.indices where found[index].id != 0 && !found[index].overlaps && found[index].cells > 0 {
                let region = found[index]
                if region.cells > merged, region.connections.contains(0) { continue }
                var smallest = Int.max, into = region.id
                for other in region.connections where other != 0 {
                    guard found[other].id != 0, !found[other].overlaps, found[other].cells < smallest, region.canJoin(found[other]),
                          found[other].canJoin(region) else { continue }
                    smallest = found[other].cells
                    into = found[other].id
                }
                guard into != region.id, into != index else { continue }
                var joining = found[index]
                guard found[into].join(&joining) else { continue }
                found[index] = joining
                for other in found.indices where found[other].id != 0 {
                    if found[other].id == region.id { found[other].id = into }
                    for at in found[other].connections.indices where found[other].connections[at] == region.id { found[other].connections[at] = into }
                    for at in found[other].stacked.indices where found[other].stacked[at] == region.id { found[other].stacked[at] = into }
                    found[other].closeUp()
                }
                hasMerged = true
            }
        }
        return Self.renumber(&found, &regions)
    }

    /// Joins what's beside each other so long as nothing's above itself.
    private func mergeLayers(_ regions: inout [Int], count: Int, minimum: Int) -> Int {
        var found = (0..<count).map { _ in Region(id: 0) }
        for z in 0..<depth {
            for x in 0..<width {
                for at in column(x, z) where regions[at] != 0 {
                    let region = regions[at]
                    found[region].cells += 1
                    for side in 0..<4 {
                        let next = floors[at].neighbor(side)
                        guard next >= 0, regions[next] != 0, regions[next] != region, !found[region].connections.contains(regions[next]) else { continue }
                        found[region].connections.append(regions[next])
                    }
                    for other in column(x, z) where regions[other] != 0 && regions[other] != region && !found[region].stacked.contains(regions[other]) {
                        found[region].stacked.append(regions[other])
                    }
                }
            }
        }
        var layer = 1
        for root in found.indices.dropFirst() where found[root].id == 0 && found[root].cells > 0 {
            found[root].id = layer
            var queue = [root], first = 0
            while first < queue.count {
                let region = queue[first]
                first += 1
                for next in found[region].connections where found[next].id == 0 && !found[root].stacked.contains(next) {
                    queue.append(next)
                    found[next].id = layer
                    for other in found[next].stacked where !found[root].stacked.contains(other) { found[root].stacked.append(other) }
                    found[root].cells += found[next].cells
                    found[next].cells = 0
                }
            }
            if found[root].cells < minimum {
                for region in queue { found[region].id = 0 }
            }
            layer += 1
        }
        return Self.renumber(&found, &regions)
    }
}

func simdMin(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> SIMD3<Float> { SIMD3(Swift.min(a.x, b.x), Swift.min(a.y, b.y), Swift.min(a.z, b.z)) }
func simdMax(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> SIMD3<Float> { SIMD3(Swift.max(a.x, b.x), Swift.max(a.y, b.y), Swift.max(a.z, b.z)) }
