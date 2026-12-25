@testable import AgentBuildViewer
import Foundation
import Testing

struct TaskColumnsTests {
    @Test func theOriginGetsAColumnOnceThereIsRoom() {
        let narrow = TaskColumns(rowWidth: 428, showsOrigin: true), wide = TaskColumns(rowWidth: 600, showsOrigin: true)
        #expect(narrow.origin == nil)
        #expect(wide.origin != nil)
        #expect(wide.lease > narrow.lease)
    }

    @Test func withoutTheOriginItsRoomGoesToTheLease() {
        let shown = TaskColumns(rowWidth: 428, showsOrigin: true), hidden = TaskColumns(rowWidth: 428, showsOrigin: false)
        #expect(hidden.lease > shown.lease)
        #expect(TaskColumns(rowWidth: TaskColumns.maxRowWidth, showsOrigin: false).origin == nil)
    }

    @Test(arguments: [true, false])
    func noColumnShrinksWhileTheWindowGrows(showsOrigin: Bool) {
        var last = TaskColumns(rowWidth: 348, showsOrigin: showsOrigin), lastTitle: CGFloat = 0
        for width in stride(from: 348, through: TaskColumns.maxRowWidth, by: 1) {
            let columns = TaskColumns(rowWidth: width, showsOrigin: showsOrigin)
            #expect(columns.lease >= last.lease)
            #expect(columns.origin ?? 0 >= last.origin ?? 0)
            if let origin = columns.origin {
                let title = width - origin - columns.lease - TaskColumns.time - 3 * TaskColumns.spacing
                #expect(title >= max(lastTitle, 219))
                lastTitle = title
            }
            last = columns
        }
    }
}
