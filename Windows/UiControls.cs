using System.Drawing.Drawing2D;

namespace Click;

internal static class Shapes
{
    public static GraphicsPath Rounded(RectangleF r, float radius = 7)
    {
        var path = new GraphicsPath(); float d = radius * 2;
        path.AddArc(r.Left, r.Top, d, d, 180, 90); path.AddArc(r.Right-d, r.Top, d, d, 270, 90);
        path.AddArc(r.Right-d, r.Bottom-d, d, d, 0, 90); path.AddArc(r.Left, r.Bottom-d, d, d, 90, 90); path.CloseFigure();
        return path;
    }
}
internal sealed class StudioButton : Button
{
    private bool hover, pressed;
    public StudioButton()
    {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer, true);
        FlatStyle = FlatStyle.Flat; FlatAppearance.BorderSize = 0;
        Font = new Font("Segoe UI", 9.5f); MinimumSize = new Size(30, 30); UseVisualStyleBackColor = false;
    }
    public override Size GetPreferredSize(Size proposedSize)
    {
        var size = TextRenderer.MeasureText(Text, Font, Size.Empty, TextFormatFlags.SingleLine);
        return new Size(Math.Max(MinimumSize.Width, size.Width + Padding.Horizontal + 16), Math.Max(MinimumSize.Height, size.Height + Padding.Vertical + 8));
    }
    protected override void OnMouseEnter(EventArgs e) { hover=true; Invalidate(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { hover=false; pressed=false; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnMouseDown(MouseEventArgs e) { pressed=true; Invalidate(); base.OnMouseDown(e); }
    protected override void OnMouseUp(MouseEventArgs e) { pressed=false; Invalidate(); base.OnMouseUp(e); }
    protected override void OnPaint(PaintEventArgs e)
    {
        e.Graphics.SmoothingMode=SmoothingMode.AntiAlias;
        e.Graphics.Clear(Parent?.BackColor ?? SystemColors.Control);
        var fill=BackColor;
        if (Enabled && (hover || pressed)) fill=ControlPaint.Dark(fill, pressed ? .12f : .04f);
        using var shape=Shapes.Rounded(new RectangleF(.5f,.5f,Width-1,Height-1),6);
        using var brush=new SolidBrush(fill); e.Graphics.FillPath(brush,shape);
        using var border=new Pen(BackColor==Ui.Accent ? Ui.Accent : Color.FromArgb(214,221,218)); e.Graphics.DrawPath(border,shape);
        TextRenderer.DrawText(e.Graphics,Text,Font,ClientRectangle,Enabled ? ForeColor : SystemColors.GrayText,
            TextFormatFlags.HorizontalCenter|TextFormatFlags.VerticalCenter|TextFormatFlags.SingleLine|TextFormatFlags.EndEllipsis);
        if (Focused && ShowFocusCues) ControlPaint.DrawFocusRectangle(e.Graphics,Rectangle.Inflate(ClientRectangle,-4,-4));
    }
}

internal static class StudioSymbols
{
    public static void Draw(Graphics g, string kind, RectangleF r, Color color)
    {
        var state=g.Save(); g.TranslateTransform(r.X,r.Y); g.ScaleTransform(r.Width/24,r.Height/24);
        g.SmoothingMode=SmoothingMode.AntiAlias;
        using var p=new Pen(color,1.65f) { StartCap=LineCap.Round, EndCap=LineCap.Round, LineJoin=LineJoin.Round };
        switch(kind)
        {
            case "clock": g.DrawEllipse(p,3,3,18,18); g.DrawLines(p,new PointF[] {new(12,6),new(12,12),new(16,14)}); break;
            case "mouse": g.DrawRoundedMouse(p); break;
            case "click": g.DrawPolygon(p,new PointF[] {new(5,3),new(19,12),new(12,14),new(9,21)}); break;
            case "keyboard": g.DrawRectangle(p,2,5,20,14); for(int y=9;y<=12;y+=3) for(int x=6;x<21;x+=4) g.DrawLine(p,x,y,x+.5f,y); g.DrawLine(p,7,16,17,16); break;
            case "text": g.DrawLine(p,5,4,19,4); g.DrawLine(p,12,4,12,20); g.DrawLine(p,8,20,16,20); break;
            case "record": g.DrawEllipse(p,3,3,18,18); using(var b=new SolidBrush(color)) g.FillEllipse(b,8,8,8,8); break;
            case "star": g.DrawPolygon(p,Enumerable.Range(0,10).Select(i=> { double a=i*Math.PI/5-Math.PI/2; float radius=i%2==0?10:4.5f; return new PointF(12+(float)Math.Cos(a)*radius,12+(float)Math.Sin(a)*radius); }).ToArray()); break;
            case "bolt": g.DrawPolygon(p,new PointF[] {new(14,2),new(5,14),new(11,14),new(10,22),new(19,10),new(13,10)}); break;
            default: for(int y=6;y<22;y+=6) { g.DrawLine(p,4,y,5,y); g.DrawLine(p,9,y,20,y); } break;
        }
        g.Restore(state);
    }
    private static void DrawRoundedMouse(this Graphics g, Pen p)
    {
        using var path=Shapes.Rounded(new RectangleF(5,2,14,20),7); g.DrawPath(p,path); g.DrawLine(p,12,3,12,9); g.DrawLine(p,6,10,18,10);
    }
}
