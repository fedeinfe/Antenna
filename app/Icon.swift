// SPDX-License-Identifier: GPL-2.0-only
import AppKit
let dir="build/Antenna.iconset"
try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
for px in [16,32,128,256,512] {
 for scale in [1,2] {
 let n=px*scale
 let img=NSImage(size: NSSize(width:n,height:n))
 img.lockFocus()
 let g=NSGraphicsContext.current!.cgContext
 g.scaleBy(x:CGFloat(n)/1024,y:CGFloat(n)/1024)
 let box=NSBezierPath(roundedRect:NSRect(x:53,y:53,width:918,height:918),xRadius:211,yRadius:211)
 NSGradient(starting:NSColor(srgbRed:0.11,green:0.25,blue:0.39,alpha:1),ending:NSColor(srgbRed:0.02,green:0.06,blue:0.14,alpha:1))!.draw(in:box,angle:-75)
 let tv=NSBezierPath(roundedRect:NSRect(x:195,y:258,width:634,height:444),xRadius:103,yRadius:103)
 tv.lineWidth=56
 NSColor.white.setStroke()
 tv.stroke()
 let a=NSBezierPath()
 a.move(to:NSPoint(x:405,y:820));a.line(to:NSPoint(x:512,y:708));a.line(to:NSPoint(x:619,y:820))
 a.lineWidth=52;a.lineCapStyle = .round;a.stroke()
 NSColor(srgbRed:0.25,green:0.92,blue:0.8,alpha:1).setFill()
 let tri=NSBezierPath()
 tri.move(to:NSPoint(x:441,y:605));tri.line(to:NSPoint(x:637,y:480));tri.line(to:NSPoint(x:441,y:355));tri.close();tri.fill()
 img.unlockFocus()
 let data=NSBitmapImageRep(data: img.tiffRepresentation!)!.representation(using:.png,properties:[:])!
 try data.write(to: URL(fileURLWithPath:"\(dir)/icon_\(px)x\(px)\(scale==2 ? "@2x" : "").png"))
 }
}
