import AppKit
let image=NSImage(size:NSSize(width:1024,height:1024))
image.lockFocus()
let c=NSGraphicsContext.current!.cgContext
let box=NSBezierPath(roundedRect:NSRect(x:100,y:100,width:824,height:824),xRadius:192,yRadius:192)
func color(_ hex:Int)->NSColor { NSColor(srgbRed:CGFloat(hex>>16)/255,green:CGFloat((hex>>8)&255)/255,blue:CGFloat(hex&255)/255,alpha:1) }
c.setShadow(offset:CGSize(width:0,height:-12),blur:25,color:NSColor.black.withAlphaComponent(0.28).cgColor)
color(0x162086).setFill();box.fill()
c.setShadow(offset:.zero,blur:0,color:nil)
NSGradient(colors:[color(0x211373),color(0x4141e9),color(0x419eff)])!.draw(in:box,angle:63)
NSColor.white.withAlphaComponent(0.24).setStroke();box.lineWidth=5;box.stroke()
for (radius,width,alpha) in [(203,24,0.42),(123,38,1.0)] {
 let arc=NSBezierPath();arc.appendArc(withCenter:NSPoint(x:412,y:610),radius:CGFloat(radius),startAngle:4,endAngle:266)
 arc.lineCapStyle = .round;arc.lineWidth=CGFloat(width);color(0x70fff1).withAlphaComponent(alpha).setStroke();arc.stroke()
}
let p=NSBezierPath()
p.move(to:CGPoint(x:412,y:610))
for (x,y) in [(792,465),(637,424),(751,298),(669,228),(557,359),(493,219)] { p.line(to:CGPoint(x:x,y:y)) }
p.close();p.lineJoinStyle = .round;p.lineWidth=28
c.setShadow(offset:CGSize(width:2,height:-12),blur:25,color:color(0x17248c).cgColor)
NSColor.white.set();p.stroke();p.fill()
c.setShadow(offset:.zero,blur:0,color:nil);p.stroke();p.fill()
image.unlockFocus()
let rep=NSBitmapImageRep(data:image.tiffRepresentation!)!
try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"Icon.png"))
