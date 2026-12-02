//
//  ResizeHandle.swift
//  WriterTex
//
//  Created by Vedant A. Desai on 12/1/26.
//

import SwiftUI

enum ResizeHandle: CaseIterable {
    case topLeft, top, topRight
    case left, right
    case bottomLeft, bottom, bottomRight
}

extension PathNode {
    func handlePoint(for handle: ResizeHandle) -> CGPoint {
        let minX = position.x - size.width / 2
        let maxX = position.x + size.width / 2
        let minY = position.y - size.height / 2
        let maxY = position.y + size.height / 2

        switch handle {
        case .topLeft:     return CGPoint(x: minX, y: minY)
        case .top:         return CGPoint(x: position.x, y: minY)
        case .topRight:    return CGPoint(x: maxX, y: minY)
        case .left:        return CGPoint(x: minX, y: position.y)
        case .right:       return CGPoint(x: maxX, y: position.y)
        case .bottomLeft:  return CGPoint(x: minX, y: maxY)
        case .bottom:      return CGPoint(x: position.x, y: maxY)
        case .bottomRight: return CGPoint(x: maxX, y: maxY)
        }
    }

    func resizeHandle(at point: CGPoint, tolerance: CGFloat = 8.0) -> ResizeHandle? {
        // Pick the closest handle in range; on small nodes the hit circles overlap,
        // and taking the first match would favor corners over the edge midpoints.
        ResizeHandle.allCases
            .map { handle -> (ResizeHandle, CGFloat) in
                let h = handlePoint(for: handle)
                return (handle, hypot(point.x - h.x, point.y - h.y))
            }
            .filter { $0.1 <= tolerance }
            .min { $0.1 < $1.1 }?
            .0
    }
}
