// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
// Native 64-bit WPF micro-physics inspired by React Bits (@react-bits):
//  1) SpringAccordionCard  — CardNav asymmetric damped spring + staggered rise (0% idle CPU)
//  2) SquishSliderBehavior — 4-state hover swell (1.15x) + drag velocity squish + spring return
//  3) WarmTooltipHost      — WarmTooltipGroup cold/warm zero-delay glide + subtle lean

using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Markup;
using System.Windows.Media;
using System.Windows.Media.Effects;
using System.Windows.Shapes;
using System.Windows.Threading;

namespace StarSoftDesktop
{
    public static class DarkTitleBar
    {
        [DllImport("dwmapi.dll")]
        private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);

        public static void Apply(Window window)
        {
            window.SourceInitialized += delegate
            {
                try
                {
                    var hwnd = new WindowInteropHelper(window).Handle;
                    if (hwnd == IntPtr.Zero) return;
                    int dark = 1;
                    // DWMWA_USE_IMMERSIVE_DARK_MODE (20 on Win10 20H1+/Win11, 19 on older Win10)
                    if (DwmSetWindowAttribute(hwnd, 20, ref dark, sizeof(int)) != 0)
                        DwmSetWindowAttribute(hwnd, 19, ref dark, sizeof(int));
                    // Win11 DWMWA_CAPTION_COLOR (35) = #0A0A0D (COLORREF = 0x00BBGGRR)
                    int captionColor = 0x000D0A0A;
                    DwmSetWindowAttribute(hwnd, 35, ref captionColor, sizeof(int));
                    // Win11 DWMWA_BORDER_COLOR (34) = #222229
                    int borderColor = 0x00292222;
                    DwmSetWindowAttribute(hwnd, 34, ref borderColor, sizeof(int));
                }
                catch { }
            };
        }
    }

    // Port of React Bits CardNav.jsx spring expansion + staggered row rise.
    // Strictly used on right-side "核心星点参数" and "工程与调整历史" collapsible cards.
    public sealed class SpringAccordionCard : Border
    {
        public StackPanel Body { get; private set; }
        public TextBlock TitleBlock { get; private set; }
        public TextBlock SummaryBlock { get; private set; }
        public Border CountPill { get; private set; }
        public TextBlock CountText { get; private set; }

        private readonly Border _clipHost;
        private readonly Border _chevBox;
        private readonly RotateTransform _chevRot;
        private readonly DockPanel _headerPanel;
        private bool _isExpanded;
        private double _p;
        private double _v;
        private long _lastTicks;
        private bool _hooked;
        private double _targetHeight;

        private static readonly Brush BrMod     = Freeze(Color.FromRgb(0x13, 0x13, 0x17));
        private static readonly Brush BrMod2    = Freeze(Color.FromRgb(0x1A, 0x1A, 0x20));
        private static readonly Brush BrLine    = Freeze(Color.FromArgb(0x14, 0xFF, 0xFF, 0xFF));
        private static readonly Brush BrText    = Freeze(Color.FromRgb(0xF4, 0xF4, 0xF1));
        private static readonly Brush BrMuted   = Freeze(Color.FromRgb(0x9A, 0x9A, 0xA4));
        private static readonly Brush BrDim     = Freeze(Color.FromRgb(0x63, 0x63, 0x6D));

        private static SolidColorBrush Freeze(Color c) { var b = new SolidColorBrush(c); b.Freeze(); return b; }

        public bool IsExpanded
        {
            get { return _isExpanded; }
            set { SetExpanded(value, true); }
        }

        public event Action<bool> ExpandedChanged;

        public SpringAccordionCard(string title, bool defaultExpanded, bool showCountPill)
        {
            Background = BrMod;
            BorderBrush = BrLine;
            BorderThickness = new Thickness(1);
            CornerRadius = new CornerRadius(16);
            Padding = new Thickness(12, 11, 12, 11);
            Margin = new Thickness(0, 0, 0, 10);

            var root = new StackPanel();

            _headerPanel = new DockPanel { Background = Brushes.Transparent, Cursor = Cursors.Hand };

            var rightWrap = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            DockPanel.SetDock(rightWrap, Dock.Right);

            SummaryBlock = new TextBlock
            {
                Foreground = BrDim,
                FontSize = 10.5,
                FontFamily = new FontFamily("Cascadia Mono, Consolas, Microsoft YaHei UI"),
                VerticalAlignment = VerticalAlignment.Center,
                Margin = new Thickness(0, 0, 7, 0),
                Visibility = defaultExpanded ? Visibility.Collapsed : Visibility.Visible
            };
            rightWrap.Children.Add(SummaryBlock);

            if (showCountPill)
            {
                CountText = new TextBlock
                {
                    Text = "0",
                    Foreground = BrMuted,
                    FontSize = 10.5,
                    FontFamily = new FontFamily("Cascadia Mono, Consolas")
                };
                CountPill = new Border
                {
                    Background = BrMod2,
                    CornerRadius = new CornerRadius(6),
                    Padding = new Thickness(7, 2, 7, 2),
                    Margin = new Thickness(0, 0, 6, 0),
                    VerticalAlignment = VerticalAlignment.Center,
                    Child = CountText
                };
                rightWrap.Children.Add(CountPill);
            }

            _chevRot = new RotateTransform(defaultExpanded ? 0 : -90);
            var chevTxt = new TextBlock
            {
                Text = "⌄",
                Foreground = BrMuted,
                FontSize = 12,
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center,
                Margin = new Thickness(0, -3, 0, 0),
                RenderTransformOrigin = new Point(0.5, 0.5),
                RenderTransform = _chevRot
            };
            _chevBox = new Border
            {
                Width = 22,
                Height = 22,
                CornerRadius = new CornerRadius(6),
                Background = BrMod2,
                Child = chevTxt
            };
            rightWrap.Children.Add(_chevBox);
            _headerPanel.Children.Add(rightWrap);

            TitleBlock = new TextBlock
            {
                Text = title,
                Foreground = BrText,
                FontSize = 12.5,
                FontWeight = FontWeights.SemiBold,
                VerticalAlignment = VerticalAlignment.Center
            };
            _headerPanel.Children.Add(TitleBlock);

            _headerPanel.MouseLeftButtonUp += delegate(object s, MouseButtonEventArgs e)
            {
                SetExpanded(!_isExpanded, true);
                e.Handled = true;
            };
            _headerPanel.MouseEnter += delegate { _chevBox.Background = Freeze(Color.FromRgb(0x25, 0x25, 0x2E)); };
            _headerPanel.MouseLeave += delegate { _chevBox.Background = BrMod2; };

            root.Children.Add(_headerPanel);

            Body = new StackPanel { Margin = new Thickness(0, 10, 0, 0) };
            _clipHost = new Border
            {
                ClipToBounds = true,
                Child = Body,
                Visibility = defaultExpanded ? Visibility.Visible : Visibility.Collapsed
            };
            root.Children.Add(_clipHost);
            Child = root;

            Unloaded += delegate { if(_hooked)SetExpanded(_isExpanded,false); };
            _isExpanded = defaultExpanded;
            _p = defaultExpanded ? 1.0 : 0.0;
            _v = 0.0;
        }

        public void SetSummary(string text)
        {
            SummaryBlock.Text = text ?? "";
            SummaryBlock.Visibility = (!_isExpanded && !string.IsNullOrEmpty(text)) ? Visibility.Visible : Visibility.Collapsed;
        }

        public void SetCount(int count)
        {
            if (CountText != null) CountText.Text = count.ToString();
        }

        public void SetExpanded(bool open, bool animate)
        {
            if (_isExpanded == open && !_hooked) return;
            _isExpanded = open;
            SummaryBlock.Visibility = (!open && !string.IsNullOrEmpty(SummaryBlock.Text)) ? Visibility.Visible : Visibility.Collapsed;
            if (ExpandedChanged != null) ExpandedChanged(open);

            if (!animate || !IsLoaded)
            {
                StopLoop();
                _p = open ? 1.0 : 0.0;
                _v = 0.0;
                _chevRot.Angle = open ? 0.0 : -90.0;
                _clipHost.Height = double.NaN;
                _clipHost.Visibility = open ? Visibility.Visible : Visibility.Collapsed;
                ResetChildTransforms(open ? 1.0 : 0.0);
                return;
            }

            if (open) {
                if(!_hooked)_clipHost.Height=0;
                _clipHost.Visibility = Visibility.Visible;
            }
            double w = ActualWidth > 24 ? ActualWidth - 24 : 300;
            Body.Measure(new Size(w, double.PositiveInfinity));
            _targetHeight = Math.Max(1.0, Body.DesiredSize.Height);
            if (!open && double.IsNaN(_clipHost.Height))
                _clipHost.Height = _clipHost.ActualHeight > 0 ? _clipHost.ActualHeight : _targetHeight;
            StartLoop();
        }

        private void StartLoop()
        {
            if (_hooked) return;
            _lastTicks = Stopwatch.GetTimestamp();
            _hooked = true;
            CompositionTarget.Rendering += OnFrame;
        }

        private void StopLoop()
        {
            if (!_hooked) return;
            _hooked = false;
            CompositionTarget.Rendering -= OnFrame;
        }

        private void OnFrame(object sender, EventArgs e)
        {
            long now = Stopwatch.GetTimestamp();
            double dt = (now - _lastTicks) / (double)Stopwatch.Frequency;
            _lastTicks = now;
            if (dt <= 0) dt = 1.0 / 60.0;
            if (dt > 0.05) dt = 0.05;

            double target = _isExpanded ? 1.0 : 0.0;
            // Exact CardNav.jsx spring integration: gentle bounce on open (zeta=0.86), zero-bounce snap on close (zeta=1.0)
            double speed = 1.55;
            double k = 160.0 * speed * speed;
            double zeta = _isExpanded ? 0.86 : 1.00;
            double sqK = Math.Sqrt(k);
            int steps = Math.Max(1, (int)Math.Ceiling(dt / (1.0 / 240.0)));
            double h = dt / steps;
            for (int i = 0; i < steps; i++)
            {
                _v += (-k * (_p - target) - 2.0 * zeta * sqK * _v) * h;
                _p += _v * h;
            }

            bool done = Math.Abs(_p - target) < 0.001 && Math.Abs(_v) < 0.003;
            if (done) { _p = target; _v = 0.0; }

            double clamped = Math.Max(0.0, _p);
            _chevRot.Angle = -90.0 + 90.0 * Math.Min(1.0, clamped);

            if (done)
            {
                StopLoop();
                if (_isExpanded)
                {
                    _clipHost.Height = double.NaN;
                    _clipHost.Visibility = Visibility.Visible;
                    ResetChildTransforms(1.0);
                }
                else
                {
                    _clipHost.Height = 0;
                    _clipHost.Visibility = Visibility.Collapsed;
                }
            }
            else
            {
                _clipHost.Height = Math.Max(0.0, clamped * _targetHeight);
                ApplyStagger(clamped);
            }
        }

        private void ApplyStagger(double p)
        {
            int count = Body.Children.Count;
            if (count == 0) return;
            double lag = count > 1 ? Math.Min(0.11, 0.55 / (count - 1)) : 0.0;
            double span = Math.Max(0.12, 1.0 - lag * (count - 1));
            for (int i = 0; i < count; i++)
            {
                var fe = Body.Children[i] as FrameworkElement;
                if (fe == null || fe.Visibility != Visibility.Visible) continue;
                double local = Math.Max(0.0, Math.Min(1.0, (p - i * lag) / span));
                double ease = 1.0 - Math.Pow(1.0 - local, 3.0);
                var tg = fe.RenderTransform as TransformGroup;
                TranslateTransform tr;
                ScaleTransform sc;
                if (tg == null || tg.Children.Count < 2)
                {
                    sc = new ScaleTransform(1, 1);
                    tr = new TranslateTransform(0, 0);
                    tg = new TransformGroup();
                    tg.Children.Add(sc);
                    tg.Children.Add(tr);
                    fe.RenderTransformOrigin = new Point(0.5, 0.5);
                    fe.RenderTransform = tg;
                }
                else
                {
                    sc = (ScaleTransform)tg.Children[0];
                    tr = (TranslateTransform)tg.Children[1];
                }
                tr.Y = (1.0 - ease) * 14.0;
                double sVal = 0.975 + 0.025 * ease;
                sc.ScaleX = sVal;
                sc.ScaleY = sVal;
                fe.Opacity = ease;
            }
        }

        private void ResetChildTransforms(double opacity)
        {
            for (int i = 0; i < Body.Children.Count; i++)
            {
                var fe = Body.Children[i] as FrameworkElement;
                if (fe == null) continue;
                fe.Opacity = opacity;
                var tg = fe.RenderTransform as TransformGroup;
                if (tg != null && tg.Children.Count >= 2)
                {
                    var sc = tg.Children[0] as ScaleTransform;
                    var tr = tg.Children[1] as TranslateTransform;
                    if (sc != null) { sc.ScaleX = 1; sc.ScaleY = 1; }
                    if (tr != null) tr.Y = 0;
                }
            }
        }
    }

    // 4-state Squish Capsule Slider physics:
    //  Rest (1.0) -> Hover (1.15x swell) -> Drag (velocity-driven volume-preserving scaleX/scaleY + boundary cushion) -> Release (spring return)
    public static class SquishSliderBehavior
    {
        private static readonly Brush BrTrack    = Freeze(Color.FromRgb(0x23, 0x23, 0x2A));
        private static readonly Brush BrTrackHov = Freeze(Color.FromRgb(0x31, 0x31, 0x3C));
        private static readonly Brush BrPorc     = Freeze(Color.FromRgb(0xF4, 0xF4, 0xF1));
        private static readonly Brush BrRing     = Freeze(Color.FromRgb(0x13, 0x13, 0x17));

        private static SolidColorBrush Freeze(Color c) { var b = new SolidColorBrush(c); b.Freeze(); return b; }

        public static Style CreateSliderStyle()
        {
            const string xaml =
                "<Style xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation'" +
                "       xmlns:x='http://schemas.microsoft.com/winfx/2006/xaml'" +
                "       TargetType='{x:Type Slider}'>" +
                "  <Setter Property='Background' Value='Transparent'/>" +
                "  <Setter Property='Height' Value='22'/>" +
                "  <Setter Property='Cursor' Value='Hand'/>" +
                "  <Setter Property='IsMoveToPointEnabled' Value='True'/>" +
                "  <Setter Property='Template'>" +
                "    <Setter.Value>" +
                "      <ControlTemplate TargetType='{x:Type Slider}'>" +
                "        <Grid VerticalAlignment='Center'>" +
                "          <Border x:Name='Rail' Height='4' CornerRadius='2' Background='#23232A' VerticalAlignment='Center'/>" +
                "          <Track x:Name='PART_Track' VerticalAlignment='Center'>" +
                "            <Track.DecreaseRepeatButton>" +
                "              <RepeatButton Command='Slider.DecreaseLarge' Focusable='False'>" +
                "                <RepeatButton.Template>" +
                "                  <ControlTemplate TargetType='{x:Type RepeatButton}'>" +
                "                    <Grid Background='Transparent' Height='20'>" +
                "                      <Border Height='4' CornerRadius='2' Background='#F4F4F1' VerticalAlignment='Center'/>" +
                "                    </Grid>" +
                "                  </ControlTemplate>" +
                "                </RepeatButton.Template>" +
                "              </RepeatButton>" +
                "            </Track.DecreaseRepeatButton>" +
                "            <Track.IncreaseRepeatButton>" +
                "              <RepeatButton Command='Slider.IncreaseLarge' Focusable='False'>" +
                "                <RepeatButton.Template>" +
                "                  <ControlTemplate TargetType='{x:Type RepeatButton}'>" +
                "                    <Border Background='Transparent' Height='20'/>" +
                "                  </ControlTemplate>" +
                "                </RepeatButton.Template>" +
                "              </RepeatButton>" +
                "            </Track.IncreaseRepeatButton>" +
                "            <Track.Thumb>" +
                "              <Thumb x:Name='PART_Thumb' Width='14' Height='22' Cursor='Hand'>" +
                "                <Thumb.Template>" +
                "                  <ControlTemplate TargetType='{x:Type Thumb}'>" +
                "                    <Grid Background='Transparent'>" +
                "                      <Border x:Name='Capsule' Width='6' Height='16' CornerRadius='3'" +
                "                              Background='#F4F4F1' BorderBrush='#131317' BorderThickness='1'" +
                "                              RenderTransformOrigin='0.5,0.5'/>" +
                "                    </Grid>" +
                "                  </ControlTemplate>" +
                "                </Thumb.Template>" +
                "              </Thumb>" +
                "            </Track.Thumb>" +
                "          </Track>" +
                "        </Grid>" +
                "        <ControlTemplate.Triggers>" +
                "          <Trigger Property='IsMouseOver' Value='True'>" +
                "            <Setter TargetName='Rail' Property='Background' Value='#31313C'/>" +
                "          </Trigger>" +
                "          <Trigger Property='IsEnabled' Value='False'>" +
                "            <Setter Property='Opacity' Value='0.34'/>" +
                "          </Trigger>" +
                "        </ControlTemplate.Triggers>" +
                "      </ControlTemplate>" +
                "    </Setter.Value>" +
                "  </Setter>" +
                "</Style>";
            return (Style)XamlReader.Parse(xaml);
        }

        public static Style CreateProgressBarStyle()
        {
            const string xaml =
                "<Style xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation'" +
                "       xmlns:x='http://schemas.microsoft.com/winfx/2006/xaml'" +
                "       TargetType='{x:Type ProgressBar}'>" +
                "  <Setter Property='Template'>" +
                "    <Setter.Value>" +
                "      <ControlTemplate TargetType='{x:Type ProgressBar}'>" +
                "        <Grid x:Name='TemplateRoot' SnapsToDevicePixels='True' ClipToBounds='True'>" +
                "          <Border x:Name='PART_Track' Background='{TemplateBinding Background}' CornerRadius='3'/>" +
                "          <Decorator x:Name='PART_Indicator' HorizontalAlignment='Left'>" +
                "            <Border x:Name='IndFill' Background='{TemplateBinding Foreground}' CornerRadius='3'/>" +
                "          </Decorator>" +
                "          <Border x:Name='PulseBar' Visibility='Collapsed' RenderTransformOrigin='0.5,0.5'" +
                "                  RenderTransform='0.32,0,0,1,0,0'" +
                "                  Background='{TemplateBinding Foreground}' CornerRadius='3' Opacity='0.85'/>" +
                "        </Grid>" +
                "        <ControlTemplate.Triggers>" +
                "          <Trigger Property='IsIndeterminate' Value='True'>" +
                "            <Setter TargetName='PART_Indicator' Property='Visibility' Value='Collapsed'/>" +
                "            <Setter TargetName='PulseBar' Property='Visibility' Value='Visible'/>" +
                "            <Trigger.EnterActions>" +
                "              <BeginStoryboard Name='Pulse'><Storyboard>" +
                "                <DoubleAnimation Storyboard.TargetName='PulseBar' Storyboard.TargetProperty='Opacity'" +
                "                  From='0.35' To='1' Duration='0:0:0.55' AutoReverse='True' RepeatBehavior='Forever'/>" +
                "              </Storyboard></BeginStoryboard>" +
                "            </Trigger.EnterActions>" +
                "            <Trigger.ExitActions><RemoveStoryboard BeginStoryboardName='Pulse'/></Trigger.ExitActions>" +
                "          </Trigger>" +
                "        </ControlTemplate.Triggers>" +
                "      </ControlTemplate>" +
                "    </Setter.Value>" +
                "  </Setter>" +
                "</Style>";
            return (Style)XamlReader.Parse(xaml);
        }

        public static Style CreateDarkScrollBarStyle()
        {
            const string xaml =
                "<Style xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation'" +
                "       xmlns:x='http://schemas.microsoft.com/winfx/2006/xaml'" +
                "       TargetType='{x:Type ScrollBar}'>" +
                "  <Setter Property='Width' Value='6'/>" +
                "  <Setter Property='MinWidth' Value='6'/>" +
                "  <Setter Property='Margin' Value='4,2,0,2'/>" +
                "  <Setter Property='Background' Value='Transparent'/>" +
                "  <Setter Property='Template'>" +
                "    <Setter.Value>" +
                "      <ControlTemplate TargetType='{x:Type ScrollBar}'>" +
                "        <Grid Background='Transparent'>" +
                "          <Track x:Name='PART_Track' IsDirectionReversed='True'>" +
                "            <Track.DecreaseRepeatButton>" +
                "              <RepeatButton Command='ScrollBar.PageUpCommand' Focusable='False' Opacity='0'/>" +
                "            </Track.DecreaseRepeatButton>" +
                "            <Track.Thumb>" +
                "              <Thumb Cursor='Hand'>" +
                "                <Thumb.Template>" +
                "                  <ControlTemplate TargetType='{x:Type Thumb}'>" +
                "                    <Border x:Name='ThumbBd' Background='#2AFFFFFF' CornerRadius='3' Margin='1,0,0,0'/>" +
                "                    <ControlTemplate.Triggers>" +
                "                      <Trigger Property='IsMouseOver' Value='True'>" +
                "                        <Setter TargetName='ThumbBd' Property='Background' Value='#55FFFFFF'/>" +
                "                      </Trigger>" +
                "                      <Trigger Property='IsDragging' Value='True'>" +
                "                        <Setter TargetName='ThumbBd' Property='Background' Value='#99F4F4F1'/>" +
                "                      </Trigger>" +
                "                    </ControlTemplate.Triggers>" +
                "                  </ControlTemplate>" +
                "                </Thumb.Template>" +
                "              </Thumb>" +
                "            </Track.Thumb>" +
                "            <Track.IncreaseRepeatButton>" +
                "              <RepeatButton Command='ScrollBar.PageDownCommand' Focusable='False' Opacity='0'/>" +
                "            </Track.IncreaseRepeatButton>" +
                "          </Track>" +
                "        </Grid>" +
                "      </ControlTemplate>" +
                "    </Setter.Value>" +
                "  </Setter>" +
                "</Style>";
            return (Style)XamlReader.Parse(xaml);
        }

        public static Style CreateDarkExpanderStyle()
        {
            const string xaml =
                "<Style xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation'" +
                "       xmlns:x='http://schemas.microsoft.com/winfx/2006/xaml'" +
                "       TargetType='{x:Type Expander}'>" +
                "  <Setter Property='Foreground' Value='#F4F4F1'/>" +
                "  <Setter Property='Template'>" +
                "    <Setter.Value>" +
                "      <ControlTemplate TargetType='{x:Type Expander}'>" +
                "        <StackPanel>" +
                "          <ToggleButton Foreground='#F4F4F1' IsChecked='{Binding IsExpanded, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}' Cursor='Hand'>" +
                "            <ToggleButton.Template>" +
                "              <ControlTemplate TargetType='{x:Type ToggleButton}'>" +
                "                <DockPanel Background='Transparent'>" +
                "                  <Border x:Name='ChevBd' DockPanel.Dock='Right' Width='22' Height='22' CornerRadius='6' Background='#1A1A20'>" +
                "                    <TextBlock x:Name='Chev' Text='›' Foreground='#9A9AA4' FontSize='12' HorizontalAlignment='Center' VerticalAlignment='Center'/>" +
                "                  </Border>" +
                "                  <ContentPresenter TextElement.Foreground='#F4F4F1' VerticalAlignment='Center'/>" +
                "                </DockPanel>" +
                "                <ControlTemplate.Triggers>" +
                "                  <Trigger Property='IsChecked' Value='True'>" +
                "                    <Setter TargetName='Chev' Property='Text' Value='⌄'/>" +
                "                  </Trigger>" +
                "                  <Trigger Property='IsMouseOver' Value='True'>" +
                "                    <Setter TargetName='ChevBd' Property='Background' Value='#25252E'/>" +
                "                  </Trigger>" +
                "                </ControlTemplate.Triggers>" +
                "              </ControlTemplate>" +
                "            </ToggleButton.Template>" +
                "            <ContentPresenter ContentSource='Header'/>" +
                "          </ToggleButton>" +
                "          <ContentPresenter x:Name='ExpandSite' Visibility='Collapsed'/>" +
                "        </StackPanel>" +
                "        <ControlTemplate.Triggers>" +
                "          <Trigger Property='IsExpanded' Value='True'>" +
                "            <Setter TargetName='ExpandSite' Property='Visibility' Value='Visible'/>" +
                "          </Trigger>" +
                "        </ControlTemplate.Triggers>" +
                "      </ControlTemplate>" +
                "    </Setter.Value>" +
                "  </Setter>" +
                "</Style>";
            return (Style)XamlReader.Parse(xaml);
        }

        public static void Attach(Slider slider)
        {
            new Controller(slider);
        }

        private sealed class Controller
        {
            private readonly Slider _slider;
            private Border _capsule;
            private ScaleTransform _scale;
            private bool _hovered;
            private bool _dragging;
            private double _sx = 1.0, _sy = 1.0;
            private double _vsx, _vsy;
            private double _velX;
            private double _boundaryPush;
            private long _lastTicks;
            private long _lastDeltaTicks;
            private bool _hooked;

            public Controller(Slider slider)
            {
                _slider = slider;
                _slider.Loaded += delegate { EnsureCapsule(); };
                _slider.MouseEnter += delegate
                {
                    _hovered = true;
                    EnsureCapsule();
                    Wake();
                };
                _slider.MouseLeave += delegate
                {
                    _hovered = false;
                    Wake();
                };
                _slider.AddHandler(Thumb.DragStartedEvent, new DragStartedEventHandler(delegate
                {
                    _dragging = true;
                    _velX = 0;
                    _boundaryPush = 0;
                    _lastDeltaTicks = Stopwatch.GetTimestamp();
                    EnsureCapsule();
                    Wake();
                }), true);
                _slider.AddHandler(Thumb.DragDeltaEvent, new DragDeltaEventHandler(delegate(object s, DragDeltaEventArgs e)
                {
                    long now = Stopwatch.GetTimestamp();
                    double dtMs = Math.Max(4.0, (now - _lastDeltaTicks) * 1000.0 / Stopwatch.Frequency);
                    _lastDeltaTicks = now;
                    double instVx = e.HorizontalChange / dtMs; // px/ms
                    _velX = _velX * 0.55 + instVx * 0.45;
                    // Soft boundary compression when pushing past 0% or 100%
                    if ((_slider.Value <= _slider.Minimum && e.HorizontalChange < 0) ||
                        (_slider.Value >= _slider.Maximum && e.HorizontalChange > 0))
                    {
                        _boundaryPush = Math.Min(0.14, _boundaryPush + Math.Abs(e.HorizontalChange) * 0.008);
                    }
                    else
                    {
                        _boundaryPush *= 0.6;
                    }
                    Wake();
                }), true);
                _slider.AddHandler(Thumb.DragCompletedEvent, new DragCompletedEventHandler(delegate
                {
                    _dragging = false;
                    _velX = 0;
                    _boundaryPush = 0;
                    Wake();
                }), true);
            }

            private void EnsureCapsule()
            {
                if (_capsule != null) return;
                _slider.ApplyTemplate();
                var track = _slider.Template != null ? _slider.Template.FindName("PART_Track", _slider) as Track : null;
                if (track == null || track.Thumb == null) return;
                track.Thumb.ApplyTemplate();
                var cap = track.Thumb.Template != null ? track.Thumb.Template.FindName("Capsule", track.Thumb) as Border : null;
                if (cap == null) return;
                _capsule = cap;
                _scale = new ScaleTransform(1.0, 1.0);
                _capsule.RenderTransform = _scale;
            }

            private void Wake()
            {
                if (_hooked || _capsule == null || !_slider.IsLoaded) return;
                _lastTicks = Stopwatch.GetTimestamp();
                _hooked = true;
                CompositionTarget.Rendering += OnFrame;
            }

            private void OnFrame(object sender, EventArgs e)
            {
                if (_capsule == null || !_slider.IsLoaded)
                {
                    _hooked = false;
                    CompositionTarget.Rendering -= OnFrame;
                    return;
                }
                long now = Stopwatch.GetTimestamp();
                double dt = (now - _lastTicks) / (double)Stopwatch.Frequency;
                _lastTicks = now;
                if (dt <= 0) dt = 1.0 / 60.0;
                if (dt > 0.05) dt = 0.05;

                // Velocity naturally decays when mouse pauses during drag
                _velX *= Math.Exp(-14.0 * dt);
                _boundaryPush *= Math.Exp(-10.0 * dt);

                double targetSX, targetSY;
                if (_dragging)
                {
                    double stretch = 1.0 + Math.Min(0.32, Math.Abs(_velX) * 0.42);
                    double swell = 1.16;
                    // Volume-preserving squish (scaleX * scaleY ~ swell^2) + boundary cushion
                    targetSX = swell * stretch * (1.0 - _boundaryPush);
                    targetSY = (swell / stretch) * (1.0 + _boundaryPush * 0.55);
                }
                else if (_hovered)
                {
                    targetSX = 1.15;
                    targetSY = 1.15;
                }
                else
                {
                    targetSX = 1.0;
                    targetSY = 1.0;
                }

                // SquishSwitch SWELL_SPRING (stiffness=520, damping=34, mass=0.6)
                double k = 520.0 / 0.6;
                double d = 34.0 / 0.6;
                int steps = Math.Max(1, (int)Math.Ceiling(dt / (1.0 / 240.0)));
                double h = dt / steps;
                for (int i = 0; i < steps; i++)
                {
                    _vsx += (-k * (_sx - targetSX) - d * _vsx) * h;
                    _sx += _vsx * h;
                    _vsy += (-k * (_sy - targetSY) - d * _vsy) * h;
                    _sy += _vsy * h;
                }

                _scale.ScaleX = Math.Max(0.75, Math.Min(1.75, _sx));
                _scale.ScaleY = Math.Max(0.75, Math.Min(1.65, _sy));

                bool settled = !_dragging
                    && Math.Abs(_sx - targetSX) < 0.002 && Math.Abs(_vsx) < 0.005
                    && Math.Abs(_sy - targetSY) < 0.002 && Math.Abs(_vsy) < 0.005;
                if (settled)
                {
                    _sx = targetSX; _sy = targetSY; _vsx = 0; _vsy = 0;
                    _scale.ScaleX = targetSX; _scale.ScaleY = targetSY;
                    _hooked = false;
                    CompositionTarget.Rendering -= OnFrame;
                }
            }
        }
    }

    // Port of React Bits WarmTooltip.jsx (WarmTooltipGroup):
    // Cold hover: 350ms delay + crisp 150ms pop-in (scale 0.94 -> 1.0)
    // Warm travel (within 300ms window): 0ms delay, spring-glides to next label with subtle ~4.5deg lean!
    public sealed class WarmTooltipHost
    {
        private readonly FrameworkElement _root;
        private readonly Canvas _layer;
        private readonly Border _pill;
        private readonly TextBlock _text;
        private readonly ScaleTransform _popScale;
        private readonly RotateTransform _leanRot;
        private readonly DispatcherTimer _coldTimer;
        private readonly DispatcherTimer _graceTimer;

        private FrameworkElement _activeTarget;
        private string _activeSide = "left";
        private string _pendingText;
        private FrameworkElement _pendingTarget;
        private string _pendingSide;
        private long _warmUntilTicks;

        private bool _open;
        private double _x, _y, _tx, _ty;
        private double _vx, _vy;
        private double _presence, _targetPresence;
        private double _lean, _vLean;
        private long _lastTicks;
        private bool _hooked;

        private static readonly Brush BrSurface = Freeze(Color.FromRgb(0x23, 0x23, 0x2B));
        private static readonly Brush BrBorder  = Freeze(Color.FromArgb(0x2E, 0xFF, 0xFF, 0xFF));
        private static readonly Brush BrInk     = Freeze(Color.FromRgb(0xF4, 0xF4, 0xF1));

        private static SolidColorBrush Freeze(Color c) { var b = new SolidColorBrush(c); b.Freeze(); return b; }

        public WarmTooltipHost(Panel hostGrid, FrameworkElement coordinateRoot)
        {
            _root = coordinateRoot;
            _layer = new Canvas { IsHitTestVisible = false };
            Grid.SetRowSpan(_layer, 10);
            Grid.SetColumnSpan(_layer, 10);
            Panel.SetZIndex(_layer, 90);
            hostGrid.Children.Add(_layer);

            _text = new TextBlock
            {
                Foreground = BrInk,
                FontSize = 11.5,
                TextWrapping = TextWrapping.Wrap,
                MaxWidth = 260,
                LineHeight = 17
            };
            _popScale = new ScaleTransform(0.94, 0.94);
            _leanRot = new RotateTransform(0);
            var tg = new TransformGroup();
            tg.Children.Add(_popScale);
            tg.Children.Add(_leanRot);

            _pill = new Border
            {
                Background = BrSurface,
                BorderBrush = BrBorder,
                BorderThickness = new Thickness(1),
                CornerRadius = new CornerRadius(10),
                Padding = new Thickness(11, 7, 11, 7),
                Child = _text,
                Visibility = Visibility.Collapsed,
                Opacity = 0,
                RenderTransformOrigin = new Point(0.5, 0.5),
                RenderTransform = tg,
                Effect = new DropShadowEffect { ShadowDepth = 6, BlurRadius = 18, Opacity = 0.52, Color = System.Windows.Media.Colors.Black }
            };
            _layer.Children.Add(_pill);

            _coldTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(350) };
            _coldTimer.Tick += delegate
            {
                _coldTimer.Stop();
                if (_pendingTarget != null && _pendingTarget.IsMouseOver)
                    ShowNow(_pendingTarget, _pendingText, _pendingSide, false);
            };
            _graceTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(85) };
            _graceTimer.Tick += delegate
            {
                _graceTimer.Stop();
                BeginClose();
            };
        }

        public void Attach(FrameworkElement target, string description, string side)
        {
            if (target == null || string.IsNullOrEmpty(description)) return;
            target.MouseEnter += delegate
            {
                _graceTimer.Stop();
                _coldTimer.Stop();
                _pendingTarget = target;
                _pendingText = description;
                _pendingSide = side ?? "left";
                bool warm = _open || Stopwatch.GetTimestamp() < _warmUntilTicks;
                if (warm) ShowNow(target, description, _pendingSide, true);
                else _coldTimer.Start();
            };
            target.MouseLeave += delegate
            {
                _coldTimer.Stop();
                if (_activeTarget == target)
                {
                    _graceTimer.Stop();
                    _graceTimer.Start();
                }
            };
            target.PreviewMouseDown += delegate
            {
                HideImmediate();
            };
        }

        public void HideImmediate()
        {
            _coldTimer.Stop();
            _graceTimer.Stop();
            _activeTarget = null;
            _open = false;
            _presence = 0;
            _targetPresence = 0;
            _pill.Visibility = Visibility.Collapsed;
            StopLoop();
        }

        private void BeginClose()
        {
            if (!_open) return;
            _open = false;
            _activeTarget = null;
            _targetPresence = 0;
            _warmUntilTicks = Stopwatch.GetTimestamp() + (long)(0.30 * Stopwatch.Frequency);
            StartLoop();
        }

        private void ShowNow(FrameworkElement target, string text, string side, bool warmMove)
        {
            if (!_root.IsLoaded || !target.IsVisible) return;
            _activeTarget = target;
            _activeSide = side;
            _text.Text = text;
            _pill.Measure(new Size(280, 200));
            double pw = _pill.DesiredSize.Width;
            double ph = _pill.DesiredSize.Height;

            Point pt;
            try { pt = target.TranslatePoint(new Point(0, 0), _root); }
            catch { return; }

            double tw = target.ActualWidth;
            double th = target.ActualHeight;
            double rw = Math.Max(300, _root.ActualWidth);
            double rh = Math.Max(200, _root.ActualHeight);
            double gap = 10.0;
            double nx, ny;

            if (side == "left")
            {
                nx = pt.X - pw - gap;
                ny = pt.Y + (th - ph) * 0.5;
            }
            else if (side == "bottom")
            {
                nx = pt.X + (tw - pw) * 0.5;
                ny = pt.Y + th + gap;
            }
            else // top
            {
                nx = pt.X + (tw - pw) * 0.5;
                ny = pt.Y - ph - gap;
            }
            nx = Math.Max(10, Math.Min(rw - pw - 10, nx));
            ny = Math.Max(10, Math.Min(rh - ph - 10, ny));

            bool wasOpen = _open;
            _open = true;
            _targetPresence = 1.0;
            _tx = nx;
            _ty = ny;
            _pill.Visibility = Visibility.Visible;

            if (!warmMove || !wasOpen)
            {
                _x = nx; _y = ny; _vx = 0; _vy = 0;
                _lean = 0; _vLean = 0;
                Canvas.SetLeft(_pill, _x);
                Canvas.SetTop(_pill, _y);
            }
            StartLoop();
        }

        private void StartLoop()
        {
            if (_hooked) return;
            _lastTicks = Stopwatch.GetTimestamp();
            _hooked = true;
            CompositionTarget.Rendering += OnFrame;
        }

        private void StopLoop()
        {
            if (!_hooked) return;
            _hooked = false;
            CompositionTarget.Rendering -= OnFrame;
        }

        private void OnFrame(object sender, EventArgs e)
        {
            long now = Stopwatch.GetTimestamp();
            double dt = (now - _lastTicks) / (double)Stopwatch.Frequency;
            _lastTicks = now;
            if (dt <= 0) dt = 1.0 / 60.0;
            if (dt > 0.05) dt = 0.05;

            // Smooth position spring (travel frequency ~ 18 rad/s, zeta ~ 0.88)
            double kPos = 340.0;
            double dPos = 2.0 * 0.88 * Math.Sqrt(kPos);
            double kLean = 320.0 / 0.62;
            double dLean = 22.0 / 0.62;
            int steps = Math.Max(1, (int)Math.Ceiling(dt / (1.0 / 240.0)));
            double h = dt / steps;
            for (int i = 0; i < steps; i++)
            {
                _vx += (-kPos * (_x - _tx) - dPos * _vx) * h;
                _x += _vx * h;
                _vy += (-kPos * (_y - _ty) - dPos * _vy) * h;
                _y += _vy * h;

                // Subtle lean proportional to primary travel offset
                double delta = (_activeSide == "left") ? (_y - _ty) : (_x - _tx);
                double targetLean = Math.Tanh(delta / 56.0) * 5.0;
                _vLean += (-kLean * (_lean - targetLean) - dLean * _vLean) * h;
                _lean += _vLean * h;
            }

            // Presence fade/pop (150ms open, 120ms close)
            double rate = _targetPresence > _presence ? (1.0 / 0.14) : (1.0 / 0.11);
            if (_presence < _targetPresence) _presence = Math.Min(_targetPresence, _presence + dt * rate);
            else _presence = Math.Max(_targetPresence, _presence - dt * rate);

            double ease = 1.0 - Math.Pow(1.0 - _presence, 3.0);
            _pill.Opacity = ease;
            double sc = 0.94 + 0.06 * ease;
            _popScale.ScaleX = sc;
            _popScale.ScaleY = sc;
            _leanRot.Angle = _lean;
            Canvas.SetLeft(_pill, _x);
            Canvas.SetTop(_pill, _y);

            bool done = Math.Abs(_presence - _targetPresence) < 0.002
                && Math.Abs(_x - _tx) < 0.25 && Math.Abs(_y - _ty) < 0.25
                && Math.Abs(_vx) < 0.5 && Math.Abs(_vy) < 0.5
                && Math.Abs(_lean) < 0.08;
            if (done)
            {
                StopLoop();
                if (!_open) _pill.Visibility = Visibility.Collapsed;
            }
        }
    }

    // Port of React Bits RubberSegment.jsx:
    // Dual-layer clipped Porcelain thumb with dilate-handoff-squash spring physics + draggable rubber-band edges (0% idle CPU).
    public sealed class RubberSegmentControl : Border
    {
        public FrameworkElement[] SlotElements { get; private set; }
        public event Action<int> SelectedIndexChanged;

        private readonly string[] _labels;
        private readonly Grid _host;
        private readonly Grid _baseGrid;
        private readonly Grid _inkGrid;
        private readonly Canvas _thumbCanvas;
        private readonly Border _thumbPill;
        private readonly RectangleGeometry _inkClip;
        private readonly double _innerRadius;
        private readonly double _fontSize;
        private readonly double _itemHeight;

        private int _selectedIndex;
        private double _edgeL, _edgeR;
        private double _startL, _startR;
        private double _dilateL, _dilateR;
        private double _targetL, _targetR;
        private double _velL, _velR;
        private double _pillAlpha = 1.0, _targetAlpha = 1.0;
        private int _phase; // 0=idle, 1=dilating, 2=landing, 3=relaxing
        private double _phaseTime;
        private int _travelDir = 1;
        private bool _dragging;
        private bool _dragLive;
        private int _downSlot = -1;
        private double _downX, _grabOffset, _dragW;
        private readonly List<KeyValuePair<double, double>> _dragHist = new List<KeyValuePair<double, double>>();
        private long _lastTicks;
        private bool _hooked;
        private bool _laidOut;

        private static readonly Brush BrTrack    = Freeze(Color.FromRgb(0x0D, 0x0D, 0x11));
        private static readonly Brush BrLine     = Freeze(Color.FromArgb(0x16, 0xFF, 0xFF, 0xFF));
        private static readonly Brush BrPorc     = Freeze(Color.FromRgb(0xF4, 0xF4, 0xF1));
        private static readonly Brush BrInkDark  = Freeze(Color.FromRgb(0x0A, 0x0A, 0x0D));
        private static readonly Brush BrMuted    = Freeze(Color.FromRgb(0x9A, 0x9A, 0xA4));
        private static readonly Brush BrHoverInk = Freeze(Color.FromRgb(0xDC, 0xDC, 0xE2));

        private static SolidColorBrush Freeze(Color c) { var b = new SolidColorBrush(c); b.Freeze(); return b; }

        public int SelectedIndex { get { return _selectedIndex; } }

        public RubberSegmentControl(string[] labels, int initialIndex, double height, double fontSize, double outerRadius, double inset)
        {
            _labels = labels ?? new string[0];
            _selectedIndex = initialIndex;
            _itemHeight = height;
            _fontSize = fontSize;
            _innerRadius = Math.Max(2.0, outerRadius - inset);

            Background = BrTrack;
            BorderBrush = BrLine;
            BorderThickness = new Thickness(1);
            CornerRadius = new CornerRadius(outerRadius);
            Padding = new Thickness(inset);
            Margin = new Thickness(0, 2, 0, 4);
            SnapsToDevicePixels = true;
            Cursor = Cursors.Hand;

            _host = new Grid { Background = Brushes.Transparent, ClipToBounds = true };

            _baseGrid = new Grid();
            _inkGrid = new Grid { IsHitTestVisible = false };
            SlotElements = new FrameworkElement[_labels.Length];

            for (int i = 0; i < _labels.Length; i++)
            {
                _baseGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                _inkGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

                var slot = new Border
                {
                    Height = _itemHeight,
                    Background = Brushes.Transparent,
                    CornerRadius = new CornerRadius(_innerRadius)
                };
                var tb = new TextBlock
                {
                    Text = _labels[i],
                    Foreground = BrMuted,
                    FontSize = _fontSize,
                    FontWeight = FontWeights.Medium,
                    HorizontalAlignment = HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Center,
                    Padding = new Thickness(4, 0, 4, 0)
                };
                slot.Child = tb;
                int cap = i;
                slot.MouseEnter += delegate { if (_selectedIndex != cap) tb.Foreground = BrHoverInk; };
                slot.MouseLeave += delegate { tb.Foreground = BrMuted; };
                Grid.SetColumn(slot, i);
                _baseGrid.Children.Add(slot);
                SlotElements[i] = slot;

                var inkSlot = new Border { Height = _itemHeight, Background = Brushes.Transparent };
                inkSlot.Child = new TextBlock
                {
                    Text = _labels[i],
                    Foreground = BrInkDark,
                    FontSize = _fontSize,
                    FontWeight = FontWeights.SemiBold,
                    HorizontalAlignment = HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Center,
                    Padding = new Thickness(4, 0, 4, 0)
                };
                Grid.SetColumn(inkSlot, i);
                _inkGrid.Children.Add(inkSlot);
            }

            _thumbPill = new Border
            {
                Background = BrPorc,
                CornerRadius = new CornerRadius(_innerRadius),
                Height = _itemHeight,
                IsHitTestVisible = false
            };
            _thumbCanvas = new Canvas { IsHitTestVisible = false, Height = _itemHeight };
            _thumbCanvas.Children.Add(_thumbPill);

            _inkClip = new RectangleGeometry(new Rect(0, 0, 0, _itemHeight), _innerRadius, _innerRadius);
            _inkGrid.Clip = _inkClip;

            _host.Children.Add(_baseGrid);
            _host.Children.Add(_thumbCanvas);
            _host.Children.Add(_inkGrid);
            Child = _host;

            _host.SizeChanged += delegate { OnResize(); };
            _host.MouseLeftButtonDown += OnHostDown;
            _host.MouseMove += OnHostMove;
            _host.MouseLeftButtonUp += OnHostUp;
            _host.LostMouseCapture += delegate { if (_dragging) FinishDrag(true, 0); };
            Unloaded += delegate { StopLoop(); };
        }

        private double SlotLeft(int i)
        {
            if (_labels.Length == 0) return 0;
            return _host.ActualWidth * i / _labels.Length;
        }

        private double SlotRight(int i)
        {
            if (_labels.Length == 0) return 0;
            return _host.ActualWidth * (i + 1) / _labels.Length;
        }

        private void OnResize()
        {
            if (_host.ActualWidth <= 1 || _labels.Length == 0) return;
            _laidOut = true;
            if (_selectedIndex >= 0 && _selectedIndex < _labels.Length)
            {
                _edgeL = _targetL = SlotLeft(_selectedIndex);
                _edgeR = _targetR = SlotRight(_selectedIndex);
                _pillAlpha = _targetAlpha = 1.0;
            }
            else
            {
                _pillAlpha = _targetAlpha = 0.0;
            }
            ApplyVisuals();
        }

        public void SetSelectedIndex(int index, bool animate)
        {
            int prev = _selectedIndex;
            _selectedIndex = index;
            if (index < 0 || index >= _labels.Length)
            {
                _targetAlpha = 0.0;
                if (!animate || !IsLoaded || !_laidOut) { _pillAlpha = 0.0; StopLoop(); ApplyVisuals(); }
                else { _phase = 2; Wake(); }
                return;
            }
            _targetAlpha = 1.0;
            if (!_laidOut || !IsLoaded || !animate || prev < 0 || prev >= _labels.Length)
            {
                if (_laidOut)
                {
                    _edgeL = _targetL = SlotLeft(index);
                    _edgeR = _targetR = SlotRight(index);
                }
                _pillAlpha = 1.0;
                _phase = 0;
                StopLoop();
                ApplyVisuals();
                return;
            }
            if (prev == index && _phase == 0 && Math.Abs(_pillAlpha - 1.0) < 0.01) return;
            BeginTravel(prev, index);
        }

        private void BeginTravel(int from, int to)
        {
            double aL = SlotLeft(from), aR = SlotRight(from);
            double bL = SlotLeft(to), bR = SlotRight(to);
            _travelDir = to >= from ? 1 : -1;
            double u = 1.0 / Math.Sqrt(Math.Max(1, Math.Abs(to - from)));
            _startL = _edgeL;
            _startR = _edgeR;
            _dilateL = bL + (Math.Min(aL, bL) - bL) * u;
            _dilateR = bR + (Math.Max(aR, bR) - bR) * u;
            _targetL = bL;
            _targetR = bR;
            _velL = 0;
            _velR = 0;
            _phase = 1;
            _phaseTime = 0;
            Wake();
        }

        private static double Rubber(double over, double dim)
        {
            const double c = 0.55;
            return (over * dim * c) / (dim + c * Math.Abs(over));
        }

        private void OnHostDown(object sender, MouseButtonEventArgs e)
        {
            if (!IsEnabled || _labels.Length == 0 || !_laidOut) return;
            double x = e.GetPosition(_host).X;
            int slot = Math.Max(0, Math.Min(_labels.Length - 1, (int)(x / Math.Max(1.0, _host.ActualWidth) * _labels.Length)));
            _downSlot = slot;
            _downX = x;
            _dragLive = false;
            _dragHist.Clear();
            _dragHist.Add(new KeyValuePair<double, double>(Stopwatch.GetTimestamp() * 1000.0 / Stopwatch.Frequency, x));

            bool onThumb = _selectedIndex >= 0 && x >= _edgeL && x <= _edgeR;
            if (onThumb)
            {
                StopLoop();
                _phase = 0;
                _grabOffset = x - _edgeL;
                _dragW = Math.Max(8.0, _edgeR - _edgeL);
            }
            if (_host.CaptureMouse()) _dragging = true;
            e.Handled = true;
        }

        private void OnHostMove(object sender, MouseEventArgs e)
        {
            if (!_dragging || _selectedIndex < 0) return;
            double x = e.GetPosition(_host).X;
            double nowMs = Stopwatch.GetTimestamp() * 1000.0 / Stopwatch.Frequency;
            _dragHist.Add(new KeyValuePair<double, double>(nowMs, x));
            if (_dragHist.Count > 8) _dragHist.RemoveAt(0);
            if (!_dragLive)
            {
                if (Math.Abs(x - _downX) < 4.0) return;
                if (_downX < _edgeL || _downX > _edgeR) return;
                _dragLive = true;
            }
            double w = _host.ActualWidth;
            double l = x - _grabOffset;
            double maxL = Math.Max(0.0, w - _dragW);
            if (l < 0) { _edgeL = 0; _edgeR = _dragW - Rubber(-l, _dragW); }
            else if (l > maxL) { _edgeR = w; _edgeL = maxL + Rubber(l - maxL, _dragW); }
            else { _edgeL = l; _edgeR = l + _dragW; }
            ApplyVisuals();
        }

        private void OnHostUp(object sender, MouseButtonEventArgs e)
        {
            if (!_dragging) return;
            double x = e.GetPosition(_host).X;
            FinishDrag(false, x);
            e.Handled = true;
        }

        private void FinishDrag(bool cancelled, double x)
        {
            bool live = _dragLive;
            int slot = _downSlot;
            _dragging = false;
            _dragLive = false;
            _downSlot = -1;
            if (_host.IsMouseCaptured) _host.ReleaseMouseCapture();

            if (cancelled)
            {
                if (_selectedIndex >= 0) BeginLand(_selectedIndex, 0, false);
                return;
            }
            if (!live)
            {
                if (slot >= 0 && slot < _labels.Length && Math.Abs(x - _downX) <= 14.0)
                {
                    int prev = _selectedIndex;
                    if (slot != prev)
                    {
                        _selectedIndex = slot;
                        if (prev >= 0 && prev < _labels.Length) BeginTravel(prev, slot);
                        else { _edgeL = _targetL = SlotLeft(slot); _edgeR = _targetR = SlotRight(slot); _pillAlpha = _targetAlpha = 1.0; ApplyVisuals(); }
                        if (SelectedIndexChanged != null) SelectedIndexChanged(slot);
                    }
                    else BeginLand(slot, 0, false);
                }
                else if (_selectedIndex >= 0) BeginLand(_selectedIndex, 0, false);
                return;
            }

            double vel = 0;
            if (_dragHist.Count >= 2)
            {
                var first = _dragHist[0];
                var last = _dragHist[_dragHist.Count - 1];
                double dtMs = last.Key - first.Key;
                if (dtMs >= 8.0) vel = (last.Value - first.Value) / dtMs * 1000.0;
            }
            double center = (_edgeL + _edgeR) * 0.5 + vel * 0.08;
            int target = Math.Max(0, Math.Min(_labels.Length - 1, (int)(center / Math.Max(1.0, _host.ActualWidth) * _labels.Length)));
            if (Math.Abs(vel) > 160.0 && target == _selectedIndex)
                target = Math.Max(0, Math.Min(_labels.Length - 1, target + (vel > 0 ? 1 : -1)));
            bool changed = target != _selectedIndex;
            _selectedIndex = target;
            BeginLand(target, Math.Max(-1400, Math.Min(1400, vel)), Math.Abs(vel) > 160.0);
            if (changed && SelectedIndexChanged != null) SelectedIndexChanged(target);
        }

        private void BeginLand(int to, double vel, bool withSquash)
        {
            _targetL = SlotLeft(to);
            _targetR = SlotRight(to);
            _travelDir = (_targetL + _targetR) >= (_edgeL + _edgeR) ? 1 : -1;
            _velL = vel;
            _velR = vel;
            _phase = withSquash ? 2 : 3;
            _phaseTime = 0;
            Wake();
        }

        private void Wake()
        {
            if (_hooked || !IsLoaded) return;
            _lastTicks = Stopwatch.GetTimestamp();
            _hooked = true;
            CompositionTarget.Rendering += OnFrame;
        }

        private void StopLoop()
        {
            if (!_hooked) return;
            _hooked = false;
            CompositionTarget.Rendering -= OnFrame;
        }

        private void OnFrame(object sender, EventArgs e)
        {
            if (!IsLoaded) { StopLoop(); return; }
            long now = Stopwatch.GetTimestamp();
            double dt = (now - _lastTicks) / (double)Stopwatch.Frequency;
            _lastTicks = now;
            if (dt <= 0) dt = 1.0 / 60.0;
            if (dt > 0.05) dt = 0.05;

            // Alpha fade (for active <-> -1 unselected state)
            if (_pillAlpha < _targetAlpha) _pillAlpha = Math.Min(_targetAlpha, _pillAlpha + dt * 7.0);
            else if (_pillAlpha > _targetAlpha) _pillAlpha = Math.Max(_targetAlpha, _pillAlpha - dt * 7.0);

            if (_phase == 1)
            {
                // Phase 1: RubberSegment DILATE (0.19s EASE_OUT) with HANDOFF at 0.105s
                _phaseTime += dt;
                double t = Math.Min(1.0, _phaseTime / 0.19);
                double ease = 1.0 - Math.Pow(1.0 - t, 3.0);
                double prevL = _edgeL, prevR = _edgeR;
                _edgeL = _startL + (_dilateL - _startL) * ease;
                _edgeR = _startR + (_dilateR - _startR) * ease;
                _velL = (_edgeL - prevL) / dt;
                _velR = (_edgeR - prevR) / dt;
                if (_phaseTime >= 0.105) { _phase = 2; _phaseTime = 0; }
            }
            else if (_phase == 2 || _phase == 3)
            {
                // Phase 2: Lead snaps to target, trail squashes 3px past target; Phase 3: relax to exact target
                double squash = _phase == 2 ? 3.0 * _travelDir : 0.0;
                double goalL = _travelDir > 0 ? (_targetL + squash) : _targetL;
                double goalR = _travelDir > 0 ? _targetR : (_targetR + squash);
                double k = _phase == 2 ? 420.0 : 540.0;
                double zeta = _phase == 2 ? 0.92 : 1.0;
                double d = 2.0 * zeta * Math.Sqrt(k);
                int steps = Math.Max(1, (int)Math.Ceiling(dt / (1.0 / 240.0)));
                double h = dt / steps;
                for (int i = 0; i < steps; i++)
                {
                    _velL += (-k * (_edgeL - goalL) - d * _velL) * h;
                    _edgeL += _velL * h;
                    _velR += (-k * (_edgeR - goalR) - d * _velR) * h;
                    _edgeR += _velR * h;
                }
                if (_phase == 2 && Math.Abs(_edgeL - goalL) < 1.2 && Math.Abs(_edgeR - goalR) < 1.2)
                {
                    _phase = 3;
                }
                else if (_phase == 3 && Math.Abs(_edgeL - _targetL) < 0.25 && Math.Abs(_edgeR - _targetR) < 0.25
                    && Math.Abs(_velL) < 1.0 && Math.Abs(_velR) < 1.0)
                {
                    _edgeL = _targetL; _edgeR = _targetR; _velL = 0; _velR = 0; _phase = 0;
                }
            }

            ApplyVisuals();
            if (_phase == 0 && Math.Abs(_pillAlpha - _targetAlpha) < 0.005)
            {
                _pillAlpha = _targetAlpha;
                ApplyVisuals();
                StopLoop();
            }
        }

        private void ApplyVisuals()
        {
            double l = Math.Max(0.0, _edgeL);
            double r = Math.Max(l, Math.Min(_host.ActualWidth, _edgeR));
            double w = Math.Max(0.0, r - l);
            Canvas.SetLeft(_thumbPill, l);
            Canvas.SetTop(_thumbPill, 0);
            _thumbPill.Width = w;
            _thumbPill.Opacity = _pillAlpha;
            _inkGrid.Opacity = _pillAlpha;
            _inkClip.Rect = new Rect(l, 0, w, _itemHeight);
        }
    }

    // Port of React Bits SquishSwitch.jsx:
    // Hover swell + pointer drag-across-midpoint + velocity-driven volume-preserving squish + FLOW_SPRING settle (0% idle CPU).
    public sealed class SquishSwitchControl : Border
    {
        public event Action<bool> Toggled;

        private readonly double _w, _h, _inset, _thumbSize, _minX, _maxX, _midX;
        private readonly Border _thumb;
        private readonly ScaleTransform _scale;
        private readonly TranslateTransform _trans;
        private readonly SolidColorBrush _trackBrush;
        private readonly SolidColorBrush _thumbBrush;

        private bool _checked;
        private bool _hovered;
        private bool _dragging;
        private bool _dragMoved;
        private bool _checkedAtPress;
        private double _downX, _grabOffset;

        private double _x, _vx;
        private double _swell = 1.0, _vSwell;
        private double _flowV, _vFlow;
        private double _colorMix;
        private long _lastTicks;
        private bool _hooked;

        public bool IsChecked
        {
            get { return _checked; }
            set { SetChecked(value, true, false); }
        }

        public SquishSwitchControl(double width, double height)
        {
            _w = width;
            _h = height;
            _inset = Math.Max(2.0, Math.Round(height * 0.13));
            _thumbSize = Math.Max(6.0, height - _inset * 2.0);
            _minX = _inset;
            _maxX = width - _inset - _thumbSize;
            _midX = (_minX + _maxX) * 0.5;
            _x = _minX;

            Width = _w;
            Height = _h;
            CornerRadius = new CornerRadius(_h * 0.5);
            Cursor = Cursors.Hand;
            VerticalAlignment = VerticalAlignment.Center;
            _trackBrush = new SolidColorBrush(Color.FromRgb(0x25, 0x25, 0x2D));
            _thumbBrush = new SolidColorBrush(Color.FromRgb(0x9A, 0x9A, 0xA4));
            Background = _trackBrush;

            _scale = new ScaleTransform(1.0, 1.0);
            _trans = new TranslateTransform(_minX, _inset);
            var tg = new TransformGroup();
            tg.Children.Add(_scale);
            tg.Children.Add(_trans);

            _thumb = new Border
            {
                Width = _thumbSize,
                Height = _thumbSize,
                CornerRadius = new CornerRadius(_thumbSize * 0.5),
                Background = _thumbBrush,
                HorizontalAlignment = HorizontalAlignment.Left,
                VerticalAlignment = VerticalAlignment.Top,
                RenderTransformOrigin = new Point(0.5, 0.5),
                RenderTransform = tg
            };
            Child = _thumb;

            MouseEnter += delegate { if (IsEnabled) { _hovered = true; Wake(); } };
            MouseLeave += delegate { _hovered = false; Wake(); };
            MouseLeftButtonDown += OnDown;
            MouseMove += OnMove;
            MouseLeftButtonUp += OnUp;
            LostMouseCapture += delegate { if (_dragging) Finish(true); };
            IsEnabledChanged += delegate { Opacity = IsEnabled ? 1.0 : 0.36; };
            Unloaded += delegate { StopLoop(); };
        }

        public void SetChecked(bool value, bool animate, bool fireEvent)
        {
            bool changed = _checked != value;
            _checked = value;
            if (!animate || !IsLoaded)
            {
                _x = _checked ? _maxX : _minX;
                _vx = 0; _flowV = 0; _vFlow = 0;
                _colorMix = _checked ? 1.0 : 0.0;
                ApplyVisuals();
                StopLoop();
            }
            else Wake();
            if (changed && fireEvent && Toggled != null) Toggled(_checked);
        }

        private void OnDown(object sender, MouseButtonEventArgs e)
        {
            if (!IsEnabled) return;
            _checkedAtPress = _checked;
            _downX = e.GetPosition(this).X;
            _grabOffset = _downX - _x;
            _dragMoved = false;
            if (CaptureMouse()) _dragging = true;
            Wake();
            e.Handled = true;
        }

        private void OnMove(object sender, MouseEventArgs e)
        {
            if (!_dragging) return;
            double lx = e.GetPosition(this).X;
            if (!_dragMoved && Math.Abs(lx - _downX) > 4.0) _dragMoved = true;
            if (!_dragMoved) return;
            double nx = Math.Max(_minX, Math.Min(_maxX, lx - _grabOffset));
            _vx = (nx - _x) * 60.0;
            _x = nx;
            _checked = nx > _midX;
            Wake();
        }

        private void OnUp(object sender, MouseButtonEventArgs e)
        {
            if (!_dragging) return;
            Finish(false);
            e.Handled = true;
        }

        private void Finish(bool cancelled)
        {
            bool moved = _dragMoved;
            bool before = _checkedAtPress;
            _dragging = false;
            _dragMoved = false;
            if (IsMouseCaptured) ReleaseMouseCapture();
            if (cancelled) _checked = before;
            else if (!moved) _checked = !_checked;
            Wake();
            if (!cancelled && _checked != before && Toggled != null) Toggled(_checked);
        }

        private void Wake()
        {
            if (_hooked || !IsLoaded) return;
            _lastTicks = Stopwatch.GetTimestamp();
            _hooked = true;
            CompositionTarget.Rendering += OnFrame;
        }

        private void StopLoop()
        {
            if (!_hooked) return;
            _hooked = false;
            CompositionTarget.Rendering -= OnFrame;
        }

        private void OnFrame(object sender, EventArgs e)
        {
            if (!IsLoaded) { StopLoop(); return; }
            long now = Stopwatch.GetTimestamp();
            double dt = (now - _lastTicks) / (double)Stopwatch.Frequency;
            _lastTicks = now;
            if (dt <= 0) dt = 1.0 / 60.0;
            if (dt > 0.05) dt = 0.05;

            double targetX = _checked ? _maxX : _minX;
            double targetSwell = _dragging ? 1.11 : (_hovered ? 1.06 : 1.0);
            double targetMix = _checked ? 1.0 : 0.0;

            int steps = Math.Max(1, (int)Math.Ceiling(dt / (1.0 / 240.0)));
            double h = dt / steps;
            for (int i = 0; i < steps; i++)
            {
                if (!_dragging)
                {
                    // SquishSwitch travel spring (stiffness=320/0.9, damping=29/0.9)
                    _vx += (-(320.0 / 0.9) * (_x - targetX) - (29.0 / 0.9) * _vx) * h;
                    _x += _vx * h;
                }
                // SWELL_SPRING (520/0.6, 34/0.6)
                _vSwell += (-(520.0 / 0.6) * (_swell - targetSwell) - (34.0 / 0.6) * _vSwell) * h;
                _swell += _vSwell * h;
                // FLOW_SPRING (320/0.6, 40/0.6) smoothing velocity for liquid squish
                _vFlow += (-(320.0 / 0.6) * (_flowV - _vx) - (40.0 / 0.6) * _vFlow) * h;
                _flowV += _vFlow * h;
            }
            if (_dragging) _vx *= Math.Exp(-14.0 * dt);
            _colorMix += (targetMix - _colorMix) * Math.Min(1.0, dt * 11.0);

            ApplyVisuals();

            bool done = !_dragging
                && Math.Abs(_x - targetX) < 0.08 && Math.Abs(_vx) < 0.5
                && Math.Abs(_swell - targetSwell) < 0.002 && Math.Abs(_vSwell) < 0.01
                && Math.Abs(_flowV) < 1.0
                && Math.Abs(_colorMix - targetMix) < 0.005;
            if (done)
            {
                _x = targetX; _vx = 0; _swell = targetSwell; _vSwell = 0; _flowV = 0; _vFlow = 0; _colorMix = targetMix;
                ApplyVisuals();
                StopLoop();
            }
        }

        private static Color LerpColor(Color a, Color b, double t)
        {
            t = Math.Max(0.0, Math.Min(1.0, t));
            return Color.FromRgb(
                (byte)Math.Round(a.R + (b.R - a.R) * t),
                (byte)Math.Round(a.G + (b.G - a.G) * t),
                (byte)Math.Round(a.B + (b.B - a.B) * t));
        }

        private void ApplyVisuals()
        {
            double stretch = 1.0 + Math.Min(0.36, Math.Abs(_flowV) / 480.0);
            _trans.X = Math.Max(_minX - 1.5, Math.Min(_maxX + 1.5, _x));
            _trans.Y = _inset;
            _scale.ScaleX = stretch * _swell;
            _scale.ScaleY = _swell / stretch;
            _trackBrush.Color = LerpColor(Color.FromRgb(0x25, 0x25, 0x2D), Color.FromRgb(0xF4, 0xF4, 0xF1), _colorMix);
            _thumbBrush.Color = LerpColor(Color.FromRgb(0x9A, 0x9A, 0xA4), Color.FromRgb(0x0A, 0x0A, 0x0D), _colorMix);
        }
    }

    // Port of React Bits StatusMark.jsx:
    // Animated vector ring for pending / running (determinate arc or spinning) / done (emerald check draw) / failed (red cross) — 0% idle CPU.
    public sealed class StatusMarkControl : Canvas
    {
        private readonly Ellipse _track;
        private readonly System.Windows.Shapes.Path _arcPath;
        private readonly System.Windows.Shapes.Path _checkPath;
        private readonly System.Windows.Shapes.Path _crossPath;
        private readonly RotateTransform _spin;
        private readonly double _r;

        private string _status = "done"; // "pending" | "running" | "done" | "failed"
        private double _progress = -1;   // < 0 indeterminate, 0..1 determinate
        private double _shownArc = 1.0;
        private double _drawT = 1.0;
        private double _spinDeg;
        private long _lastTicks;
        private bool _hooked;

        private static readonly Brush BrTrack  = Freeze(Color.FromArgb(0x24, 0xF4, 0xF4, 0xF1));
        private static readonly Brush BrPorc   = Freeze(Color.FromRgb(0xF4, 0xF4, 0xF1));
        private static readonly Brush BrMint   = Freeze(Color.FromRgb(0x34, 0xD3, 0x99));
        private static readonly Brush BrErr    = Freeze(Color.FromRgb(0xF8, 0x71, 0x71));

        private static SolidColorBrush Freeze(Color c) { var b = new SolidColorBrush(c); b.Freeze(); return b; }

        public StatusMarkControl(double size)
        {
            Width = size;
            Height = size;
            _r = (size - 3.0) * 0.5;
            VerticalAlignment = VerticalAlignment.Center;

            _track = new Ellipse
            {
                Width = _r * 2, Height = _r * 2,
                Stroke = BrTrack, StrokeThickness = 1.6
            };
            Canvas.SetLeft(_track, size * 0.5 - _r);
            Canvas.SetTop(_track, size * 0.5 - _r);

            _spin = new RotateTransform(0, size * 0.5, size * 0.5);
            _arcPath = new System.Windows.Shapes.Path
            {
                Stroke = BrMint,
                StrokeThickness = 1.7,
                StrokeStartLineCap = PenLineCap.Round,
                StrokeEndLineCap = PenLineCap.Round,
                RenderTransform = _spin
            };

            double s = size / 24.0;
            _checkPath = new System.Windows.Shapes.Path
            {
                Stroke = BrMint,
                StrokeThickness = 2.0,
                StrokeStartLineCap = PenLineCap.Round,
                StrokeEndLineCap = PenLineCap.Round,
                StrokeLineJoin = PenLineJoin.Round,
                Data = Geometry.Parse(string.Format(System.Globalization.CultureInfo.InvariantCulture,
                    "M {0:0.##},{1:0.##} L {2:0.##},{3:0.##} L {4:0.##},{5:0.##}",
                    7.2 * s, 12.2 * s, 10.6 * s, 15.4 * s, 16.8 * s, 8.6 * s)),
                StrokeDashArray = new DoubleCollection { 100, 100 }
            };
            _crossPath = new System.Windows.Shapes.Path
            {
                Stroke = BrErr,
                StrokeThickness = 1.9,
                StrokeStartLineCap = PenLineCap.Round,
                Data = Geometry.Parse(string.Format(System.Globalization.CultureInfo.InvariantCulture,
                    "M {0:0.##},{1:0.##} L {2:0.##},{3:0.##} M {2:0.##},{1:0.##} L {0:0.##},{3:0.##}",
                    8.4 * s, 8.4 * s, 15.6 * s, 15.6 * s)),
                Visibility = Visibility.Collapsed
            };

            Children.Add(_track);
            Children.Add(_arcPath);
            Children.Add(_checkPath);
            Children.Add(_crossPath);
            // A busy overlay can be built before the window loads and reused many times.
            Loaded += delegate { if (_status == "running" && IsVisible) Wake(); };
            IsVisibleChanged += delegate {
                if (!IsVisible) StopLoop();
                else if (_status == "running") Wake();
            };
            Unloaded += delegate { StopLoop(); };
            ApplyVisuals();
        }

        public void SetState(string status, double progress)
        {
            bool changed = _status != status || Math.Abs(_progress - progress) > 0.005;
            if (!changed) return;
            bool becameTerminal = _status != status && (status == "done" || status == "failed");
            _status = status;
            _progress = progress;
            if (becameTerminal) _drawT = 0.0;
            if (!IsLoaded || !IsVisible)
            {
                _shownArc = status == "running" ? (progress < 0 ? 0.65 : Math.Max(0.06, Math.Min(1.0, progress))) : 1.0;
                _drawT = 1.0;
                _spinDeg = 0;
                ApplyVisuals();
                return;
            }
            Wake();
        }

        private void Wake()
        {
            if (_hooked || !IsLoaded || !IsVisible) return;
            _lastTicks = Stopwatch.GetTimestamp();
            _hooked = true;
            CompositionTarget.Rendering += OnFrame;
        }

        private void StopLoop()
        {
            if (!_hooked) return;
            _hooked = false;
            CompositionTarget.Rendering -= OnFrame;
        }

        private void OnFrame(object sender, EventArgs e)
        {
            if (!IsLoaded || !IsVisible) { StopLoop(); return; }
            long now = Stopwatch.GetTimestamp();
            double dt = (now - _lastTicks) / (double)Stopwatch.Frequency;
            _lastTicks = now;
            if (dt <= 0) dt = 1.0 / 60.0;
            if (dt > 0.05) dt = 0.05;

            bool indeterminate = _status == "running" && _progress < 0;
            double targetArc = _status == "running" ? (indeterminate ? 0.62 : Math.Max(0.08, Math.Min(1.0, _progress))) : 1.0;
            _shownArc += (targetArc - _shownArc) * Math.Min(1.0, dt * 12.0);
            if (indeterminate) _spinDeg = (_spinDeg + dt * 330.0) % 360.0;
            else _spinDeg *= Math.Exp(-16.0 * dt);

            if (_status == "done" || _status == "failed")
                _drawT = Math.Min(1.0, _drawT + dt * 5.0);
            else _drawT = 0.0;

            ApplyVisuals();

            bool done = !indeterminate
                && Math.Abs(_shownArc - targetArc) < 0.005
                && Math.Abs(_spinDeg) < 0.5
                && ((_status != "done" && _status != "failed") || _drawT >= 0.999);
            if (done)
            {
                _shownArc = targetArc;
                _spinDeg = 0;
                ApplyVisuals();
                StopLoop();
            }
        }

        private void ApplyVisuals()
        {
            double cx = Width * 0.5, cy = Height * 0.5;
            _arcPath.Stroke = _status == "failed" ? BrErr : (_status == "done" ? BrMint : BrPorc);
            _spin.Angle = _spinDeg;
            double frac = Math.Max(0.02, Math.Min(0.999, _shownArc));
            double rad = frac * 2.0 * Math.PI;
            double x0 = cx, y0 = cy - _r;
            double x1 = cx + _r * Math.Sin(rad), y1 = cy - _r * Math.Cos(rad);
            var fig = new PathFigure { StartPoint = new Point(x0, y0), IsClosed = false };
            fig.Segments.Add(new ArcSegment(new Point(x1, y1), new Size(_r, _r), 0, frac > 0.5, SweepDirection.Clockwise, true));
            var geo = new PathGeometry();
            geo.Figures.Add(fig);
            _arcPath.Data = geo;

            _checkPath.Visibility = _status == "done" ? Visibility.Visible : Visibility.Collapsed;
            if (_status == "done")
            {
                double e = 1.0 - Math.Pow(1.0 - _drawT, 3.0);
                _checkPath.StrokeDashArray = new DoubleCollection { Math.Max(0.01, e * 14.0), 100.0 };
                _checkPath.Opacity = Math.Min(1.0, e * 1.4);
            }
            _crossPath.Visibility = _status == "failed" ? Visibility.Visible : Visibility.Collapsed;
            if (_status == "failed") _crossPath.Opacity = _drawT;
        }
    }

    // Port of React Bits GlideSelect.jsx menu: smooth pop-open + gliding hover highlight pill (0% idle CPU).
    public sealed class GlideMenuController
    {
        private readonly Border _card;
        private readonly Border _pill;
        private readonly TranslateTransform _pillTrans;
        private readonly ScaleTransform _popScale;
        private readonly TranslateTransform _popTrans;
        private double _y, _ty, _vy;
        private double _pillAlpha, _targetPillAlpha;
        private double _popT, _targetPopT;
        private long _lastTicks;
        private bool _hooked;

        public GlideMenuController(Border card, Canvas pillLayer, double width)
        {
            _card = card;
            _popScale = new ScaleTransform(0.96, 0.96);
            _popTrans = new TranslateTransform(0, -4);
            var tg = new TransformGroup();
            tg.Children.Add(_popScale);
            tg.Children.Add(_popTrans);
            _card.RenderTransformOrigin = new Point(0.05, 0.0);
            _card.RenderTransform = tg;

            _pillTrans = new TranslateTransform(0, 0);
            var pillBg = new SolidColorBrush(Color.FromRgb(0x25, 0x25, 0x2F));
            pillBg.Freeze();
            _pill = new Border
            {
                Width = width,
                Height = 34,
                CornerRadius = new CornerRadius(9),
                Background = pillBg,
                Opacity = 0,
                IsHitTestVisible = false,
                RenderTransform = _pillTrans
            };
            pillLayer.Children.Add(_pill);
            _card.MouseLeave += delegate { _targetPillAlpha = 0; Wake(); };
            _card.Unloaded += delegate { StopLoop(); };
        }

        public void AttachItem(FrameworkElement item, Panel listRoot)
        {
            item.MouseEnter += delegate
            {
                if (!item.IsEnabled || !_card.IsVisible) return;
                try
                {
                    var pt = item.TranslatePoint(new Point(0, 0), listRoot);
                    bool jump = _pillAlpha < 0.05;
                    _ty = pt.Y;
                    if (jump) { _y = _ty; _vy = 0; }
                    _pill.Height = item.ActualHeight > 0 ? item.ActualHeight : 34;
                    _targetPillAlpha = 1.0;
                    Wake();
                }
                catch { }
            };
        }

        public void Open()
        {
            _card.Visibility = Visibility.Visible;
            _popT = 0.0;
            _targetPopT = 1.0;
            _pillAlpha = 0.0;
            _targetPillAlpha = 0.0;
            ApplyVisuals();
            Wake();
        }

        public void CloseImmediate()
        {
            StopLoop();
            _popT = 0; _targetPopT = 0; _pillAlpha = 0; _targetPillAlpha = 0;
            _card.Visibility = Visibility.Collapsed;
        }

        private void Wake()
        {
            if (_hooked || !_card.IsLoaded) return;
            _lastTicks = Stopwatch.GetTimestamp();
            _hooked = true;
            CompositionTarget.Rendering += OnFrame;
        }

        private void StopLoop()
        {
            if (!_hooked) return;
            _hooked = false;
            CompositionTarget.Rendering -= OnFrame;
        }

        private void OnFrame(object sender, EventArgs e)
        {
            if (!_card.IsLoaded || !_card.IsVisible) { StopLoop(); return; }
            long now = Stopwatch.GetTimestamp();
            double dt = (now - _lastTicks) / (double)Stopwatch.Frequency;
            _lastTicks = now;
            if (dt <= 0) dt = 1.0 / 60.0;
            if (dt > 0.05) dt = 0.05;

            _popT = Math.Min(1.0, _popT + dt / 0.16);
            if (_pillAlpha < _targetPillAlpha) _pillAlpha = Math.Min(_targetPillAlpha, _pillAlpha + dt * 9.0);
            else _pillAlpha = Math.Max(_targetPillAlpha, _pillAlpha - dt * 9.0);

            int steps = Math.Max(1, (int)Math.Ceiling(dt / (1.0 / 240.0)));
            double h = dt / steps;
            for (int i = 0; i < steps; i++)
            {
                _vy += (-420.0 * (_y - _ty) - 2.0 * 0.92 * Math.Sqrt(420.0) * _vy) * h;
                _y += _vy * h;
            }
            ApplyVisuals();

            bool done = Math.Abs(_popT - _targetPopT) < 0.005
                && Math.Abs(_pillAlpha - _targetPillAlpha) < 0.005
                && Math.Abs(_y - _ty) < 0.2 && Math.Abs(_vy) < 0.5;
            if (done) { _popT = _targetPopT; _pillAlpha = _targetPillAlpha; _y = _ty; _vy = 0; ApplyVisuals(); StopLoop(); }
        }

        private void ApplyVisuals()
        {
            double e = 1.0 - Math.Pow(1.0 - _popT, 3.0);
            _card.Opacity = e;
            _popScale.ScaleX = 0.96 + 0.04 * e;
            _popScale.ScaleY = 0.96 + 0.04 * e;
            _popTrans.Y = -4.0 * (1.0 - e);
            _pillTrans.Y = _y;
            _pill.Opacity = _pillAlpha;
        }
    }

    // Lightweight 150ms micro-reveal helper (FadeContent / CardNav rise) — zero idle CPU.
    public static class MotionReveal
    {
        public static void PulseIn(FrameworkElement el, double offsetY)
        {
            if (el == null || !el.IsLoaded) return;
            var tr = new TranslateTransform(0, offsetY);
            el.RenderTransform = tr;
            el.Opacity = 0.35;
            long start = Stopwatch.GetTimestamp();
            EventHandler handler = null;
            handler = delegate
            {
                if (!el.IsLoaded || el.Visibility != Visibility.Visible)
                {
                    CompositionTarget.Rendering -= handler;
                    tr.Y = 0; el.Opacity = 1.0;
                    return;
                }
                double t = (Stopwatch.GetTimestamp() - start) / (double)Stopwatch.Frequency / 0.15;
                if (t >= 1.0)
                {
                    CompositionTarget.Rendering -= handler;
                    tr.Y = 0; el.Opacity = 1.0;
                    return;
                }
                double ease = 1.0 - Math.Pow(1.0 - t, 3.0);
                tr.Y = offsetY * (1.0 - ease);
                el.Opacity = 0.35 + 0.65 * ease;
            };
            CompositionTarget.Rendering += handler;
        }
    }
}
