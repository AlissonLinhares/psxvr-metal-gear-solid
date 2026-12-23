using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace ReIntegral
{
    /// <summary>Colours, fonts and sizes of the launcher. Layouts are written in 96 DPI pixels.</summary>
    public static class Neon
    {
        public static readonly Color Background = Color.FromArgb(5, 6, 8), Text = Color.FromArgb(223, 253, 251);
        public static readonly Color Muted = Color.FromArgb(127, 165, 166), Border = Color.FromArgb(29, 74, 76);
        public static readonly Color Field = Color.FromArgb(7, 13, 15), Selected = Color.FromArgb(15, 58, 59);
        public static readonly Color Track = Color.FromArgb(23, 55, 57), Accent = Color.FromArgb(31, 239, 228);
        public static readonly Color OnAccent = Color.FromArgb(2, 26, 25), Grid = Color.FromArgb(15, 69, 71);
        // The slant of the logo's letters, about 14 degrees.
        private const float Slant = 0.25F;

        /// <summary>Screen pixels per layout pixel. Tests change it to draw the window as on another screen.</summary>
        public static float Scale = SystemScale();

        private static float SystemScale()
        {
            using (Graphics screen = Graphics.FromHwnd(IntPtr.Zero)) return screen.DpiX / 96F;
        }

        public static int Px(float value) { return (int)Math.Round(value * Scale); }

        public static Font Font(float size, FontStyle style = FontStyle.Regular)
        {
            return new Font("Segoe UI", size * Scale, style, GraphicsUnit.Pixel);
        }

        public static Color Mix(Color from, Color to, float amount)
        {
            return Color.FromArgb((int)(from.R + (to.R - from.R) * amount), (int)(from.G + (to.G - from.G) * amount),
                (int)(from.B + (to.B - from.B) * amount));
        }

        /// <summary>A colour as it looks on a disabled control.</summary>
        public static Color Dim(Color color, bool enabled) { return enabled ? color : Mix(color, Background, 0.58F); }

        public static PointF[] Slanted(RectangleF area)
        {
            float shift = area.Height * Slant;
            return new[] { new PointF(area.Left + shift, area.Top), new PointF(area.Right, area.Top),
                new PointF(area.Right - shift, area.Bottom), new PointF(area.Left, area.Bottom) };
        }

        /// <summary>The slanted shape of the tabs and buttons, with a second line inside for the keyboard focus.</summary>
        public static void DrawSlanted(Graphics graphics, Size size, Color fill, Color line, float width, Color focus)
        {
            graphics.SmoothingMode = SmoothingMode.AntiAlias;
            float edge = width * Scale, half = edge / 2 + 0.5F;
            var shape = Slanted(new RectangleF(half, half, size.Width - 2 * half - 1, size.Height - 2 * half - 1));
            using (var brush = new SolidBrush(fill)) graphics.FillPolygon(brush, shape);
            using (var pen = new Pen(line, edge)) graphics.DrawPolygon(pen, shape);
            if (!focus.IsEmpty)
            {
                float inset = 4 * Scale;
                using (var pen = new Pen(focus, Scale))
                    graphics.DrawPolygon(pen, Slanted(new RectangleF(half + inset * 1.4F, half + inset,
                        size.Width - 2 * half - 1 - 2.8F * inset, size.Height - 2 * half - 1 - 2 * inset)));
            }
            graphics.SmoothingMode = SmoothingMode.Default;
        }

        public static void DrawText(Graphics graphics, string text, Font font, Rectangle area, Color color, TextFormatFlags flags)
        {
            TextRenderer.DrawText(graphics, text, font, area, color, flags | TextFormatFlags.NoPadding | TextFormatFlags.NoPrefix);
        }

        public static void Frame(Graphics graphics, Rectangle area, Color color, int width)
        {
            using (var brush = new SolidBrush(color))
            {
                graphics.FillRectangle(brush, area.Left, area.Top, area.Width, width);
                graphics.FillRectangle(brush, area.Left, area.Bottom - width, area.Width, width);
                graphics.FillRectangle(brush, area.Left, area.Top, width, area.Height);
                graphics.FillRectangle(brush, area.Right - width, area.Top, width, area.Height);
            }
        }

        [DllImport("dwmapi.dll")]
        private static extern int DwmSetWindowAttribute(IntPtr window, int attribute, ref int value, int size);

        [DllImport("uxtheme.dll", CharSet = CharSet.Unicode)]
        private static extern int SetWindowTheme(IntPtr window, string application, string list);

        /// <summary>Asks Windows for a dark title bar; older versions keep the light one.</summary>
        public static void DarkTitleBar(IntPtr window)
        {
            int dark = 1;
            try
            {
                if (DwmSetWindowAttribute(window, 20, ref dark, 4) != 0) DwmSetWindowAttribute(window, 19, ref dark, 4);
            }
            catch (DllNotFoundException) { }
            catch (EntryPointNotFoundException) { }
        }

        public static void DarkScrollBars(IntPtr window)
        {
            try { SetWindowTheme(window, "DarkMode_Explorer", null); }
            catch (DllNotFoundException) { }
            catch (EntryPointNotFoundException) { }
        }
    }

    /// <summary>One line of text that keeps its colour, only darker, when it is disabled.</summary>
    public sealed class NeonLabel : Label
    {
        public NeonLabel()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer, true);
            ForeColor = Neon.Text;
            TextAlign = ContentAlignment.MiddleLeft;
        }

        protected override void OnPaint(PaintEventArgs args)
        {
            var flags = TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis;
            if (TextAlign == ContentAlignment.MiddleRight) flags |= TextFormatFlags.Right;
            if (TextAlign == ContentAlignment.MiddleCenter) flags |= TextFormatFlags.HorizontalCenter;
            Neon.DrawText(args.Graphics, Text, Font, ClientRectangle, Neon.Dim(ForeColor, Enabled), flags);
        }
    }

    /// <summary>A slanted button: filled for the main action, an outline for the others, square beside a field.</summary>
    public sealed class NeonButton : Button
    {
        private bool hovered, pressed;
        public bool Filled { get; set; }
        public bool Square { get; set; }

        public NeonButton()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer, true);
            Cursor = Cursors.Hand;
        }

        protected override void OnMouseEnter(EventArgs args) { hovered = true; Invalidate(); base.OnMouseEnter(args); }
        protected override void OnMouseLeave(EventArgs args) { hovered = pressed = false; Invalidate(); base.OnMouseLeave(args); }
        protected override void OnMouseDown(MouseEventArgs args) { pressed = true; Invalidate(); base.OnMouseDown(args); }
        protected override void OnMouseUp(MouseEventArgs args) { pressed = false; Invalidate(); base.OnMouseUp(args); }
        protected override void OnKeyDown(KeyEventArgs args) { if (args.KeyCode == Keys.Space) pressed = true; Invalidate(); base.OnKeyDown(args); }
        protected override void OnKeyUp(KeyEventArgs args) { pressed = false; Invalidate(); base.OnKeyUp(args); }
        protected override void OnEnabledChanged(EventArgs args) { pressed = false; Invalidate(); base.OnEnabledChanged(args); }

        protected override void OnPaint(PaintEventArgs args)
        {
            args.Graphics.Clear(Neon.Background);
            bool focused = Focused && ShowFocusCues;
            Color fill, line, text;
            if (Filled)
            {
                fill = pressed ? Neon.Mix(Neon.Accent, Neon.Background, 0.3F) : hovered ? Neon.Mix(Neon.Accent, Color.White, 0.35F) : Neon.Accent;
                line = fill;
                text = Neon.OnAccent;
                if (!Enabled) { fill = Neon.Selected; line = Neon.Selected; text = Neon.Muted; }
            }
            else
            {
                fill = pressed ? Neon.Selected : hovered ? Neon.Mix(Neon.Background, Neon.Selected, 0.55F) : Neon.Field;
                line = Square && !hovered && !focused ? Neon.Border : Neon.Accent;
                text = Square && !hovered ? Neon.Text : Neon.Accent;
                if (!Enabled) { fill = Neon.Background; line = Neon.Dim(Neon.Border, false); text = Neon.Dim(Neon.Muted, false); }
            }
            if (Square)
            {
                using (var brush = new SolidBrush(fill)) args.Graphics.FillRectangle(brush, ClientRectangle);
                Neon.Frame(args.Graphics, ClientRectangle, line, Math.Max(1, Neon.Px(focused ? 2 : 1)));
            }
            else Neon.DrawSlanted(args.Graphics, Size, fill, line, 1.5F, focused ? (Filled ? Neon.OnAccent : Neon.Accent) : Color.Empty);
            Neon.DrawText(args.Graphics, Text, Font, ClientRectangle, text,
                TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine);
        }
    }

    /// <summary>A checkbox with a title and a muted hint under it.</summary>
    public sealed class NeonCheck : CheckBox
    {
        private readonly Font hintFont = Neon.Font(12);
        private bool hovered;
        public string Hint { get; set; }

        public NeonCheck()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer, true);
            Hint = "";
            Cursor = Cursors.Hand;
        }

        protected override void OnMouseEnter(EventArgs args) { hovered = true; Invalidate(); base.OnMouseEnter(args); }
        protected override void OnMouseLeave(EventArgs args) { hovered = false; Invalidate(); base.OnMouseLeave(args); }

        /// <summary>The width the title and the hint need, for the layout checks.</summary>
        public int RequiredWidth
        {
            get
            {
                return Neon.Px(27) + Math.Max(TextRenderer.MeasureText(Text, Font, Size.Empty, TextFormatFlags.NoPadding).Width,
                    TextRenderer.MeasureText(Hint, hintFont, Size.Empty, TextFormatFlags.NoPadding).Width);
            }
        }

        protected override void OnPaint(PaintEventArgs args)
        {
            var graphics = args.Graphics;
            graphics.Clear(Neon.Background);
            int box = Neon.Px(17), line = Neon.Px(20), left = Neon.Px(27);
            int titleHeight = Hint.Length == 0 ? Height : line;
            var square = new Rectangle(0, (titleHeight - box) / 2 + (Hint.Length == 0 ? 0 : Neon.Px(1)), box, box);
            bool focused = Focused && ShowFocusCues;
            using (var brush = new SolidBrush(Neon.Dim(Checked ? Neon.Accent : Neon.Field, Enabled))) graphics.FillRectangle(brush, square);
            Color edge = Checked || hovered || focused ? Neon.Accent : Neon.Mix(Neon.Border, Neon.Muted, 0.35F);
            Neon.Frame(graphics, square, Neon.Dim(edge, Enabled), Math.Max(1, Neon.Px(1)));
            if (Checked)
            {
                graphics.SmoothingMode = SmoothingMode.AntiAlias;
                using (var pen = new Pen(Neon.OnAccent, 2.2F * Neon.Scale))
                    graphics.DrawLines(pen, new[] { new PointF(square.Left + box * 0.22F, square.Top + box * 0.52F),
                        new PointF(square.Left + box * 0.43F, square.Top + box * 0.73F),
                        new PointF(square.Left + box * 0.80F, square.Top + box * 0.27F) });
                graphics.SmoothingMode = SmoothingMode.Default;
            }
            var flags = TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis;
            Neon.DrawText(graphics, Text, Font, new Rectangle(left, 0, Width - left, titleHeight),
                Neon.Dim(focused ? Neon.Accent : Neon.Text, Enabled), flags);
            if (Hint.Length != 0)
                Neon.DrawText(graphics, Hint, hintFont, new Rectangle(left, titleHeight, Width - left, Height - titleHeight),
                    Neon.Dim(Neon.Muted, Enabled), TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis);
        }

        protected override void Dispose(bool disposing) { if (disposing) hintFont.Dispose(); base.Dispose(disposing); }
    }

    /// <summary>A radio button drawn as a card with a title and a hint.</summary>
    public sealed class NeonCard : RadioButton
    {
        private readonly Font hintFont = Neon.Font(12.5F);
        private bool hovered;
        public string Hint { get; set; }

        public NeonCard()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer, true);
            Hint = "";
            Cursor = Cursors.Hand;
        }

        protected override void OnMouseEnter(EventArgs args) { hovered = true; Invalidate(); base.OnMouseEnter(args); }
        protected override void OnMouseLeave(EventArgs args) { hovered = false; Invalidate(); base.OnMouseLeave(args); }

        protected override void OnPaint(PaintEventArgs args)
        {
            var graphics = args.Graphics;
            graphics.Clear(hovered && Enabled ? Neon.Mix(Neon.Field, Neon.Selected, 0.4F) : Neon.Field);
            Neon.Frame(graphics, ClientRectangle, Neon.Dim(Checked ? Neon.Accent : hovered ? Neon.Muted : Neon.Border, Enabled),
                Math.Max(1, Neon.Px(Checked ? 2 : 1)));
            if (Focused && ShowFocusCues)
                Neon.Frame(graphics, Rectangle.Inflate(ClientRectangle, -Neon.Px(4), -Neon.Px(4)), Neon.Muted, Math.Max(1, Neon.Px(1)));
            int left = Neon.Px(16), half = Height / 2;
            var flags = TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis;
            Neon.DrawText(graphics, Text, Font, new Rectangle(left, 0, Width - 2 * left, half + Neon.Px(1)),
                Neon.Dim(Checked ? Neon.Accent : Neon.Text, Enabled), flags | TextFormatFlags.Bottom);
            Neon.DrawText(graphics, Hint, hintFont, new Rectangle(left, half + Neon.Px(2), Width - 2 * left, half - Neon.Px(4)),
                Neon.Dim(Neon.Muted, Enabled), flags);
        }

        protected override void Dispose(bool disposing) { if (disposing) hintFont.Dispose(); base.Dispose(disposing); }
    }

    /// <summary>Base of the controls drawn here from nothing: focus, hover and redrawing.</summary>
    public abstract class NeonControl : Control
    {
        protected int Hot = -1;

        protected NeonControl()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer |
                ControlStyles.ResizeRedraw | ControlStyles.Selectable, true);
            TabStop = true;
            Cursor = Cursors.Hand;
        }

        protected bool ShowsFocus { get { return Focused && ShowFocusCues; } }
        protected override void OnGotFocus(EventArgs args) { Invalidate(); base.OnGotFocus(args); }
        protected override void OnLostFocus(EventArgs args) { Invalidate(); base.OnLostFocus(args); }
        protected override void OnEnabledChanged(EventArgs args) { Hot = -1; Invalidate(); base.OnEnabledChanged(args); }
        protected override void OnMouseLeave(EventArgs args) { Hot = -1; Invalidate(); base.OnMouseLeave(args); }

        protected void SetHot(int index) { if (Hot != index) { Hot = index; Invalidate(); } }
    }

    /// <summary>One choice of a few, side by side. The arrow keys change it.</summary>
    public sealed class NeonSegments : NeonControl
    {
        private readonly string[] values, labels;
        private int selected;
        public event EventHandler SelectedIndexChanged;

        public NeonSegments(string[] choices, string[] captions)
        {
            values = choices;
            labels = captions;
        }

        public int SelectedIndex
        {
            get { return selected; }
            set
            {
                if (value < 0 || value >= values.Length) throw new ArgumentOutOfRangeException("value");
                if (value == selected) return;
                selected = value;
                Invalidate();
                if (SelectedIndexChanged != null) SelectedIndexChanged(this, EventArgs.Empty);
            }
        }

        public string SelectedItem
        {
            get { return values[selected]; }
            set { SelectedIndex = Array.IndexOf(values, value); }
        }

        private int At(int x) { return Math.Max(0, Math.Min(values.Length - 1, x * values.Length / Math.Max(1, Width))); }
        protected override void OnMouseMove(MouseEventArgs args) { SetHot(At(args.X)); base.OnMouseMove(args); }
        protected override void OnMouseDown(MouseEventArgs args)
        {
            if (args.Button == MouseButtons.Left) { Focus(); SelectedIndex = At(args.X); }
            base.OnMouseDown(args);
        }

        protected override bool IsInputKey(Keys key) { return key == Keys.Left || key == Keys.Right || base.IsInputKey(key); }
        protected override void OnKeyDown(KeyEventArgs args)
        {
            if (args.KeyCode == Keys.Left) SelectedIndex = Math.Max(0, selected - 1);
            if (args.KeyCode == Keys.Right) SelectedIndex = Math.Min(values.Length - 1, selected + 1);
            if (args.KeyCode == Keys.Space) SelectedIndex = (selected + 1) % values.Length;
            base.OnKeyDown(args);
        }

        protected override void OnPaint(PaintEventArgs args)
        {
            args.Graphics.Clear(Neon.Field);
            for (int index = 0; index < values.Length; ++index)
            {
                int left = Width * index / values.Length;
                var area = new Rectangle(left, 0, Width * (index + 1) / values.Length - left, Height);
                bool chosen = index == selected;
                if (chosen || index == Hot)
                    using (var brush = new SolidBrush(Neon.Dim(chosen ? Neon.Selected : Neon.Mix(Neon.Field, Neon.Selected, 0.45F), Enabled)))
                        args.Graphics.FillRectangle(brush, area);
                Neon.DrawText(args.Graphics, labels[index], Font, area, Neon.Dim(chosen ? Neon.Accent : Neon.Muted, Enabled),
                    TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine);
            }
            Neon.Frame(args.Graphics, ClientRectangle, Neon.Dim(ShowsFocus ? Neon.Accent : Neon.Border, Enabled), Math.Max(1, Neon.Px(1)));
        }
    }

    /// <summary>A slider moved with the mouse or with the arrow, page, Home and End keys.</summary>
    public sealed class NeonSlider : NeonControl
    {
        private int current;
        private bool dragging;
        public int Minimum { get; set; }
        public int Maximum { get; set; }
        public int LargeChange { get; set; }
        public event EventHandler ValueChanged;

        public int Value
        {
            get { return current; }
            set
            {
                value = Math.Max(Minimum, Math.Min(Maximum, value));
                if (value == current) return;
                current = value;
                Invalidate();
                if (ValueChanged != null) ValueChanged(this, EventArgs.Empty);
            }
        }

        private int Knob { get { return Neon.Px(16); } }
        private float Position(int value) { return Knob / 2F + (Width - Knob) * (value - Minimum) / (float)(Maximum - Minimum); }

        private void MoveTo(int x)
        {
            Value = Minimum + (int)Math.Round((x - Knob / 2F) * (Maximum - Minimum) / Math.Max(1, Width - Knob));
        }

        protected override void OnMouseDown(MouseEventArgs args)
        {
            if (args.Button == MouseButtons.Left) { Focus(); dragging = true; MoveTo(args.X); }
            base.OnMouseDown(args);
        }
        protected override void OnMouseMove(MouseEventArgs args) { SetHot(0); if (dragging) MoveTo(args.X); base.OnMouseMove(args); }
        protected override void OnMouseUp(MouseEventArgs args) { dragging = false; base.OnMouseUp(args); }

        protected override bool IsInputKey(Keys key)
        {
            return key == Keys.Left || key == Keys.Right || key == Keys.Up || key == Keys.Down || base.IsInputKey(key);
        }

        protected override void OnKeyDown(KeyEventArgs args)
        {
            switch (args.KeyCode)
            {
                case Keys.Left: case Keys.Down: Value -= 1; break;
                case Keys.Right: case Keys.Up: Value += 1; break;
                case Keys.PageDown: Value -= LargeChange; break;
                case Keys.PageUp: Value += LargeChange; break;
                case Keys.Home: Value = Minimum; break;
                case Keys.End: Value = Maximum; break;
            }
            base.OnKeyDown(args);
        }

        protected override void OnPaint(PaintEventArgs args)
        {
            var graphics = args.Graphics;
            graphics.Clear(Neon.Background);
            float middle = Height / 2F, thick = 4 * Neon.Scale, at = Position(current);
            float zero = Position(Math.Max(Minimum, Math.Min(Maximum, 0)));
            using (var brush = new SolidBrush(Neon.Dim(Neon.Track, Enabled)))
            {
                graphics.FillRectangle(brush, Knob / 2F, middle - thick / 2, Width - Knob, thick);
                graphics.FillRectangle(brush, zero - Neon.Scale / 2, middle + 11 * Neon.Scale, Neon.Scale, 4 * Neon.Scale);
            }
            using (var brush = new SolidBrush(Neon.Dim(Neon.Accent, Enabled)))
            {
                graphics.FillRectangle(brush, Math.Min(zero, at), middle - thick / 2, Math.Abs(at - zero), thick);
                graphics.SmoothingMode = SmoothingMode.AntiAlias;
                if (ShowsFocus || Hot == 0)
                    using (var ring = new SolidBrush(Neon.Selected))
                        graphics.FillPolygon(ring, Neon.Slanted(new RectangleF(at - 9 * Neon.Scale, middle - 13 * Neon.Scale,
                            18 * Neon.Scale, 26 * Neon.Scale)));
                graphics.FillPolygon(brush, Neon.Slanted(new RectangleF(at - 6 * Neon.Scale, middle - 9 * Neon.Scale,
                    12 * Neon.Scale, 18 * Neon.Scale)));
            }
        }
    }

    /// <summary>A text field in a square frame.</summary>
    public sealed class NeonField : Panel
    {
        private readonly TextBox box;

        public NeonField(TextBox field)
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer |
                ControlStyles.ResizeRedraw, true);
            box = field;
            BackColor = field.BackColor = Neon.Field;
            field.ForeColor = Neon.Text;
            field.BorderStyle = BorderStyle.None;
            Controls.Add(field);
            EventHandler redraw = delegate { Invalidate(); };
            field.GotFocus += redraw;
            field.LostFocus += redraw;
        }

        protected override void OnLayout(LayoutEventArgs args)
        {
            base.OnLayout(args);
            int side = Neon.Px(9);
            box.SetBounds(side, (Height - box.Height) / 2, Math.Max(1, Width - 2 * side), box.Height);
        }

        protected override void OnMouseDown(MouseEventArgs args) { box.Focus(); base.OnMouseDown(args); }

        protected override void OnPaint(PaintEventArgs args)
        {
            args.Graphics.Clear(Neon.Field);
            Neon.Frame(args.Graphics, ClientRectangle, Neon.Dim(box.Focused ? Neon.Accent : Neon.Border, Enabled), Math.Max(1, Neon.Px(1)));
        }
    }

    /// <summary>The standard list box, drawn in the launcher's colours.</summary>
    public sealed class NeonCombo : ComboBox
    {
        private const int PaintMessage = 0x000F, PrintMessage = 0x0317, PrintClientMessage = 0x0318, ListColorMessage = 0x0134;

        public NeonCombo()
        {
            DrawMode = DrawMode.OwnerDrawFixed;
            DropDownStyle = ComboBoxStyle.DropDownList;
            FlatStyle = FlatStyle.Flat;
            BackColor = Neon.Field;
            ForeColor = Neon.Text;
        }

        protected override void OnFontChanged(EventArgs args)
        {
            base.OnFontChanged(args);
            ItemHeight = Neon.Px(24);
        }

        protected override void OnDrawItem(DrawItemEventArgs args)
        {
            bool edit = (args.State & DrawItemState.ComboBoxEdit) != 0, chosen = (args.State & DrawItemState.Selected) != 0 && !edit;
            using (var brush = new SolidBrush(chosen ? Neon.Selected : Neon.Field)) args.Graphics.FillRectangle(brush, args.Bounds);
            if (args.Index < 0) return;
            var area = new Rectangle(args.Bounds.Left + Neon.Px(6), args.Bounds.Top, args.Bounds.Width - Neon.Px(8), args.Bounds.Height);
            Neon.DrawText(args.Graphics, GetItemText(Items[args.Index]), Font, area, Neon.Dim(chosen ? Neon.Accent : Neon.Text, Enabled),
                TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis);
        }

        protected override void OnGotFocus(EventArgs args) { Invalidate(); base.OnGotFocus(args); }
        protected override void OnLostFocus(EventArgs args) { Invalidate(); base.OnLostFocus(args); }

        protected override void WndProc(ref Message message)
        {
            base.WndProc(ref message);
            if (message.Msg == PaintMessage)
                using (var graphics = CreateGraphics()) DrawFrame(graphics);
            else if ((message.Msg == PrintMessage || message.Msg == PrintClientMessage) && message.WParam != IntPtr.Zero)
                using (var graphics = Graphics.FromHdc(message.WParam)) DrawFrame(graphics);
            else if (message.Msg == ListColorMessage) DarkList(message.LParam);
        }

        private IntPtr darkList;

        private void DarkList(IntPtr list)
        {
            if (list == darkList) return;
            darkList = list;
            Neon.DarkScrollBars(list);
        }

        // The frame and the arrow, over the light ones of Windows.
        private void DrawFrame(Graphics graphics)
        {
            int button = SystemInformation.VerticalScrollBarWidth + Neon.Px(4);
            var arrow = new Rectangle(Width - button, 0, button, Height);
            using (var brush = new SolidBrush(Neon.Field)) graphics.FillRectangle(brush, arrow);
            Neon.Frame(graphics, ClientRectangle, Neon.Field, Math.Max(2, Neon.Px(3)));
            Neon.Frame(graphics, ClientRectangle, Neon.Dim(Focused ? Neon.Accent : Neon.Border, Enabled), Math.Max(1, Neon.Px(1)));
            float x = arrow.Left + arrow.Width / 2F - Neon.Px(2), y = Height / 2F, size = 4.5F * Neon.Scale;
            graphics.SmoothingMode = SmoothingMode.AntiAlias;
            using (var pen = new Pen(Neon.Dim(Neon.Accent, Enabled), 1.8F * Neon.Scale))
                graphics.DrawLines(pen, new[] { new PointF(x - size, y - size / 2), new PointF(x, y + size / 2), new PointF(x + size, y - size / 2) });
        }
    }

    /// <summary>Slanted tabs over their pages. The arrow keys and Ctrl+Tab change the page.</summary>
    public sealed class NeonTabs : Control
    {
        private const int StripHeight = 38, Gap = 6;
        private readonly Strip strip;
        private readonly List<Panel> pages = new List<Panel>();
        private int selected;

        public NeonTabs()
        {
            SetStyle(ControlStyles.Selectable, false);
            TabStop = false;
            strip = new Strip(this) { TabIndex = 0 };
            Controls.Add(strip);
        }

        public IList<Panel> Pages { get { return pages; } }

        public Panel AddPage(string title)
        {
            var page = new Panel { Text = title, BackColor = Neon.Background, Visible = pages.Count == 0, TabIndex = pages.Count + 1 };
            pages.Add(page);
            Controls.Add(page);
            strip.SetBounds(0, 0, Width, StripHeight);
            page.SetBounds(0, StripHeight + 14, Width, Height - StripHeight - 14);
            return page;
        }

        public int SelectedIndex
        {
            get { return selected; }
            set
            {
                if (value < 0 || value >= pages.Count) throw new ArgumentOutOfRangeException("value");
                selected = value;
                for (int index = 0; index < pages.Count; ++index) pages[index].Visible = index == value;
                strip.Invalidate();
            }
        }

        public void Cycle(int step)
        {
            SelectedIndex = (selected + pages.Count + step) % pages.Count;
            strip.Focus();
        }

        private sealed class Strip : NeonControl
        {
            private readonly NeonTabs owner;
            public Strip(NeonTabs tabs) { owner = tabs; }

            private int At(int x) { return Math.Max(0, Math.Min(owner.pages.Count - 1, x * owner.pages.Count / Math.Max(1, Width))); }
            protected override void OnMouseMove(MouseEventArgs args) { SetHot(At(args.X)); base.OnMouseMove(args); }

            protected override void OnMouseDown(MouseEventArgs args)
            {
                if (args.Button == MouseButtons.Left) { Focus(); owner.SelectedIndex = At(args.X); }
                base.OnMouseDown(args);
            }

            protected override bool IsInputKey(Keys key) { return key == Keys.Left || key == Keys.Right || base.IsInputKey(key); }

            protected override void OnKeyDown(KeyEventArgs args)
            {
                if (args.KeyCode == Keys.Left) owner.SelectedIndex = Math.Max(0, owner.selected - 1);
                if (args.KeyCode == Keys.Right) owner.SelectedIndex = Math.Min(owner.pages.Count - 1, owner.selected + 1);
                base.OnKeyDown(args);
            }

            protected override void OnPaint(PaintEventArgs args)
            {
                args.Graphics.Clear(Neon.Background);
                int count = owner.pages.Count, gap = Neon.Px(Gap);
                float slant = Height * 0.25F;
                // Neighbouring slanted sides run parallel, so the shapes may overlap by the slant.
                float width = (Width - gap * (count - 1) + slant * (count - 1)) / count;
                for (int index = 0; index < count; ++index)
                {
                    float left = index * (width + gap - slant);
                    bool chosen = index == owner.selected, hot = index == Hot;
                    Color fill = chosen ? Neon.Dim(Neon.Accent, Enabled) : hot ? Neon.Mix(Neon.Background, Neon.Selected, 0.6F) : Neon.Background;
                    Color line = chosen ? fill : Neon.Dim(hot ? Neon.Accent : Neon.Border, Enabled);
                    var state = args.Graphics.Save();
                    args.Graphics.TranslateTransform(left, 0);
                    Neon.DrawSlanted(args.Graphics, new Size((int)width, Height), fill, line, 1.2F, chosen && ShowsFocus ? Neon.OnAccent : Color.Empty);
                    args.Graphics.Restore(state);
                    Neon.DrawText(args.Graphics, owner.pages[index].Text, Font, new Rectangle((int)left, 0, (int)width, Height),
                        chosen ? Neon.OnAccent : Neon.Dim(hot ? Neon.Text : Neon.Muted, Enabled),
                        TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine);
                }
            }
        }
    }

    /// <summary>The logo over a perspective floor that fades out towards the horizon.</summary>
    public sealed class NeonHero : Control
    {
        private readonly Image logo;

        public NeonHero()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer |
                ControlStyles.ResizeRedraw, true);
            SetStyle(ControlStyles.Selectable, false);
            TabStop = false;
            using (var stream = System.Reflection.Assembly.GetExecutingAssembly().GetManifestResourceStream("logo.png"))
            using (var source = Image.FromStream(stream)) logo = new Bitmap(source);
        }

        protected override void OnPaint(PaintEventArgs args)
        {
            var graphics = args.Graphics;
            graphics.Clear(Neon.Background);
            graphics.SmoothingMode = SmoothingMode.AntiAlias;
            float horizon = Height * 0.30F, floor = Height - horizon, middle = Width / 2F;
            using (var fade = new LinearGradientBrush(new RectangleF(0, horizon - 1, Width, floor + 2),
                Color.FromArgb(0, Neon.Grid), Neon.Grid, LinearGradientMode.Vertical))
            using (var pen = new Pen(fade, Math.Max(1, Neon.Scale)))
            {
                for (int line = -24; line <= 24; ++line)
                    graphics.DrawLine(pen, middle + line * Width * 0.012F, horizon, middle + line * Width * 0.085F, Height);
                for (int depth = 1; depth < 14; ++depth)
                {
                    float y = horizon + floor / (1 + (depth - 1) * 0.42F);
                    graphics.DrawLine(pen, 0, y - 1, Width, y - 1);
                }
            }
            float width = Math.Min(Neon.Px(530), Width - Neon.Px(24)), height = width * logo.Height / logo.Width;
            graphics.InterpolationMode = InterpolationMode.HighQualityBicubic;
            graphics.PixelOffsetMode = PixelOffsetMode.HighQuality;
            graphics.DrawImage(logo, (Width - width) / 2, (Height - height) / 2, width, height);
        }

        protected override void Dispose(bool disposing) { if (disposing) logo.Dispose(); base.Dispose(disposing); }
    }

    /// <summary>A thin accent bar. Without a percentage it runs from side to side.</summary>
    public sealed class NeonProgress : Control
    {
        private readonly Timer timer = new Timer { Interval = 30 };
        private int? percentage;
        private int step;

        public NeonProgress()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer, true);
            SetStyle(ControlStyles.Selectable, false);
            TabStop = false;
            timer.Tick += delegate { step = (step + 1) % 100; Invalidate(); };
        }

        public int? Percentage
        {
            get { return percentage; }
            set { percentage = value; timer.Enabled = Visible && !value.HasValue; Invalidate(); }
        }

        protected override void OnVisibleChanged(EventArgs args) { timer.Enabled = Visible && !percentage.HasValue; base.OnVisibleChanged(args); }

        protected override void OnPaint(PaintEventArgs args)
        {
            args.Graphics.Clear(Neon.Track);
            using (var brush = new SolidBrush(Neon.Accent))
                if (percentage.HasValue) args.Graphics.FillRectangle(brush, 0, 0, Width * percentage.Value / 100F, Height);
                else args.Graphics.FillRectangle(brush, (step / 100F * 1.25F - 0.25F) * Width, 0, Width * 0.25F, Height);
        }

        protected override void Dispose(bool disposing) { if (disposing) timer.Dispose(); base.Dispose(disposing); }
    }
}
