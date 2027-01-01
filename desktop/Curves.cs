// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Shapes;

namespace StarSoftDesktop
{
    public partial class MainWindow
    {
        private Canvas _plot;
        private StackPanel _curveEditor;
        private RubberSegmentControl _regions;
        private TextBlock _curveReading;
        private RubberSegmentControl _curveModes;
        private TextBlock _legacyCurveNote;
        private int _region;
        private int _point = -1;
        private bool _draggingCurve, _dirtyCurve, _removingPoint;
        private const int PlotSize = 256, PlotPad = 10;

        private static string CurveModeKey(int region) { return region == 0 ? "inCurveMode" : "outCurveMode"; }

        private int CurveMode(int region)
        {
            int mode;
            return _params.detail != null && _params.detail.TryGetValue(CurveModeKey(region),out mode)
                ? mode : (GetUserCurve(region)==null ? 0 : 2);
        }

        private string CurveSummary(int region)
        {
            int mode=CurveMode(region);
            return mode==1 ? "曲线" : mode==2 ? "旧叠加" : _params.detail[region==0?"inner":"outer"]+"%";
        }

        private void SetCurveMode(int mode)
        {
            if (_params.detail == null || mode == CurveMode(_region)) return;
            _params.detail[CurveModeKey(_region)]=mode;
            _point=-1;
            DrawCurve();
            UpdateCollapsibleSummaries();
            ParametersChanged();
        }

        private void BuildMagnitudeControls(StackPanel parent, bool custom)
        {
            string prefix=custom?"curveMag":"mag";
            var group=Section(parent,prefix+"Group");
            CheckOption(group,custom?"curveGraded":"graded",custom?"曲线 · 按亮度分档缩星":"滑块 · 按亮度分档缩星",
                "按原始星表调节保护。100% 沿用原保护，越低越保留星点。同一滤镜内使用此方式的区域共享分档。");
            var bands=Section(group,prefix+"Levels");
            Knob(bands,prefix+"Main","主星","%","最高亮度一档，向左保护星核。");
            Knob(bands,prefix+"Bright","次亮星","%","调节亮星与主星的层次。");
            Knob(bands,prefix+"Middle","中亮星","%","调节中等亮度星点的缩星力度。");
            Knob(bands,prefix+"Fine","普通细星","%","保留银河内部与外围原有的疏密差。");
            Knob(bands,prefix+"Dust","极暗碎星","%","只调整已检测星点的保护程度。");
        }

        private int[][] GetUserCurve(int region)
        {
            return region == 0 ? _params.inCurve : _params.outCurve;
        }

        private void SetUserCurve(int region, int[][] pts)
        {
            int[][] norm = NormalizeUserCurve(pts);
            if (region == 0) _params.inCurve = norm;
            else _params.outCurve = norm;
            if (_params.detail != null) _params.detail[CurveModeKey(region)]=1;
        }

        private static int[][] NormalizeUserCurve(int[][] pts)
        {
            if (pts == null || pts.Length < 2) return null;
            if (pts.Length == 2 && pts[0][0] == 0 && pts[0][1] == 0 && pts[1][0] == 255 && pts[1][1] == 255) return null;
            var copy = new int[pts.Length][];
            for (int i = 0; i < pts.Length; i++) copy[i] = new[] { pts[i][0], pts[i][1] };
            return copy;
        }

        private List<int[]> EditablePoints(int region)
        {
            var raw = GetUserCurve(region);
            if (raw == null || raw.Length < 2)
                return new List<int[]> { new[] { 0, 0 }, new[] { 255, 255 } };
            return raw.Select(p => new[] { p[0], p[1] }).ToList();
        }

        private void BuildCurveEditor(StackPanel parent)
        {
            _belongs["inCurveMode"]=_belongs["outCurveMode"]=1;
            _regions = SegmentedRow(parent, new[] { "银河内", "银河外" }, i =>
            {
                _region = i;
                _point = -1;
                DrawCurve();
            });
            _curveModes=SegmentedRow(parent,new[]{"强度滑块","自定义曲线"},SetCurveMode);
            _curveModes.Margin=new Thickness(0,6,0,4);
            _legacyCurveNote=new TextBlock{
                Text="旧工程保留了滑块与曲线的叠加。选择上方任一方式后，本区只使用该项。",
                TextWrapping=TextWrapping.Wrap,FontSize=12,Foreground=BrMuted,Margin=new Thickness(2,6,2,6)
            };
            parent.Children.Add(_legacyCurveNote);
            Knob(Section(parent,"innerSlider"),"inner","银河内缩星","%","银河亮区内的缩星力度（0–200%）。");
            Knob(Section(parent,"outerSlider"),"outer","银河外缩星","%","银河暗空外的缩星力度（0–200%）。");
            _curveEditor=new StackPanel();
            parent.Children.Add(_curveEditor);

            var plotFrame = new Border
            {
                Background = BrCanvasBg, BorderBrush = BrLine, BorderThickness = new Thickness(1),
                CornerRadius = new CornerRadius(10), Padding = new Thickness(2),
                Margin = new Thickness(0, 8, 0, 6),
                HorizontalAlignment = HorizontalAlignment.Center
            };
            _plot = new Canvas
            {
                Width = PlotSize + 2 * PlotPad,
                Height = PlotSize + 2 * PlotPad,
                Background = BrCanvasBg,
                Cursor = Cursors.Cross,
                Focusable = true
            };
            plotFrame.Child = _plot;
            _curveEditor.Children.Add(plotFrame);

            _curveReading = new TextBlock
            {
                Text = "点曲线添加控制点 · 拖出框外或右键删除",
                Foreground = BrMuted,
                FontSize = 11,
                FontFamily = MonoFont,
                HorizontalAlignment = HorizontalAlignment.Center,
                Margin = new Thickness(0, 0, 0, 8)
            };
            _curveEditor.Children.Add(_curveReading);

            _plot.MouseLeftButtonDown += (s, e) =>
            {
                if (_source == null || !CanExport) return;
                if (_tooltip != null) _tooltip.HideImmediate();
                var p = e.GetPosition(_plot);
                var pts = EditablePoints(_region);
                int hit = FindHitPoint(pts, p);
                if (e.ClickCount == 2 && hit > 0 && hit < pts.Count - 1)
                {
                    pts.RemoveAt(hit);
                    _point = -1;
                    SetUserCurve(_region, pts.ToArray());
                    DrawCurve();
                    ParametersChanged();
                    e.Handled = true;
                    return;
                }
                if (hit >= 0)
                {
                    _point = hit;
                }
                else
                {
                    if (pts.Count >= 16) return;
                    int nx = Math.Max(1, Math.Min(254, (int)Math.Round(p.X - PlotPad)));
                    int ny = Math.Max(0, Math.Min(255, (int)Math.Round(PlotSize - (p.Y - PlotPad))));
                    int insertAt = 1;
                    while (insertAt < pts.Count && pts[insertAt][0] < nx) insertAt++;
                    int loX = pts[insertAt - 1][0] + 2;
                    int hiX = (insertAt < pts.Count ? pts[insertAt][0] : 255) - 2;
                    if (loX > hiX) return;
                    nx = Math.Max(loX, Math.Min(hiX, nx));
                    pts.Insert(insertAt, new[] { nx, ny });
                    _point = insertAt;
                    SetUserCurve(_region, pts.ToArray());
                    _dirtyCurve = true;
                }
                _plot.Focus();
                if (!_plot.CaptureMouse()) { CommitCurve(); return; }
                _draggingCurve = true;
                BeginAdjustment(_plot);
                _removingPoint = false;
                DrawCurve();
                if (_dirtyCurve) ParametersChanged();
                e.Handled = true;
            };

            _plot.MouseRightButtonDown += (s, e) =>
            {
                if (_source == null || !CanExport || _draggingCurve) return;
                var pts = EditablePoints(_region);
                int hit = FindHitPoint(pts, e.GetPosition(_plot));
                if (hit > 0 && hit < pts.Count - 1)
                {
                    pts.RemoveAt(hit);
                    _point = -1;
                    SetUserCurve(_region, pts.ToArray());
                    DrawCurve();
                    ParametersChanged();
                    e.Handled = true;
                }
            };

            _plot.MouseMove += (s, e) =>
            {
                if (!_draggingCurve || e.LeftButton != MouseButtonState.Pressed || _point < 0) return;
                var pos = e.GetPosition(_plot);
                var pts = EditablePoints(_region);
                if (_point >= pts.Count) return;
                bool isInterior = _point > 0 && _point < pts.Count - 1;
                double outMargin = 26.0;
                bool outside = isInterior && (pos.X < -outMargin || pos.X > _plot.Width + outMargin || pos.Y < -outMargin || pos.Y > _plot.Height + outMargin);
                if (outside)
                {
                    if (!_removingPoint)
                    {
                        _removingPoint = true;
                        _dirtyCurve = true;
                        DrawCurve();
                        var previewPts = new List<int[]>(pts);
                        previewPts.RemoveAt(_point);
                        SetUserCurve(_region, previewPts.ToArray());
                        ParametersChanged();
                        SetUserCurve(_region, pts.ToArray());
                    }
                    return;
                }
                _removingPoint = false;
                int rawX = (int)Math.Round(pos.X - PlotPad);
                int rawY = (int)Math.Round(PlotSize - (pos.Y - PlotPad));
                MoveActivePoint(rawX, rawY, true);
            };

            _plot.MouseLeftButtonUp += (s, e) => { if (_draggingCurve) _plot.ReleaseMouseCapture(); };
            _plot.LostMouseCapture += (s, e) =>
            {
                if (!_draggingCurve) return;
                _draggingCurve = false;
                if (_removingPoint && _point > 0)
                {
                    var pts = EditablePoints(_region);
                    if (_point < pts.Count - 1)
                    {
                        pts.RemoveAt(_point);
                        SetUserCurve(_region, pts.ToArray());
                        _dirtyCurve = true;
                    }
                    _point = -1;
                }
                _removingPoint = false;
                DrawCurve();
                CommitCurve();
                EndAdjustment(_plot);
            };

            _plot.KeyDown += (s, e) =>
            {
                if (_source == null || _draggingCurve) return;
                var pts = EditablePoints(_region);
                if (e.Key == Key.Delete || e.Key == Key.Back)
                {
                    if (_point > 0 && _point < pts.Count - 1)
                    {
                        pts.RemoveAt(_point);
                        _point = -1;
                        SetUserCurve(_region, pts.ToArray());
                        DrawCurve();
                        ParametersChanged();
                        e.Handled = true;
                    }
                    return;
                }
                if (_point < 0 || _point >= pts.Count) return;
                int step = (Keyboard.Modifiers & ModifierKeys.Shift) != 0 ? 5 : 1;
                if (e.Key == Key.Left || e.Key == Key.Right)
                {
                    MoveActivePoint(pts[_point][0] + (e.Key == Key.Left ? -step : step), pts[_point][1], true);
                    CommitCurve();
                    e.Handled = true;
                }
                else if (e.Key == Key.Up || e.Key == Key.Down)
                {
                    MoveActivePoint(pts[_point][0], pts[_point][1] + (e.Key == Key.Up ? step : -step), true);
                    CommitCurve();
                    e.Handled = true;
                }
            };

            ButtonRow(_curveEditor, new[] { "重置本区曲线" }, i =>
            {
                SetUserCurve(_region, null);
                _point = -1;
                DrawCurve();
                ParametersChanged();
            });
        }

        private int FindHitPoint(List<int[]> pts, Point p)
        {
            int best = -1;
            double bestD = 12.0;
            for (int i = 0; i < pts.Count; i++)
            {
                double px = PlotPad + pts[i][0];
                double py = PlotPad + (255 - pts[i][1]);
                double d = Math.Sqrt((p.X - px) * (p.X - px) + (p.Y - py) * (p.Y - py));
                if (d < bestD) { bestD = d; best = i; }
            }
            return best;
        }

        private void MoveActivePoint(int targetX, int targetY, bool live)
        {
            var pts = EditablePoints(_region);
            if (_point < 0 || _point >= pts.Count) return;
            int minX = _point == 0 ? 0 : pts[_point - 1][0] + 2;
            int maxX = _point == pts.Count - 1 ? 255 : pts[_point + 1][0] - 2;
            int nx = Math.Max(minX, Math.Min(maxX, targetX));
            int ny = Math.Max(0, Math.Min(255, targetY));
            if (pts[_point][0] == nx && pts[_point][1] == ny) return;
            pts[_point][0] = nx;
            pts[_point][1] = ny;
            SetUserCurve(_region, pts.ToArray());
            _dirtyCurve = true;
            DrawCurve();
            if (live && _dragOwner == _plot) ParametersChanged();
        }

        // Programmatic helper for automated tests (adds or moves an ACR point)
        private void SetAcrPointForTest(int x, int y)
        {
            var pts = EditablePoints(_region);
            int idx = pts.FindIndex(p => Math.Abs(p[0] - x) <= 2);
            if (idx >= 0) { _point = idx; MoveActivePoint(x, y, false); return; }
            int insertAt = 1;
            while (insertAt < pts.Count && pts[insertAt][0] < x) insertAt++;
            pts.Insert(insertAt, new[] { x, y });
            _point = insertAt;
            SetUserCurve(_region, pts.ToArray());
            _dirtyCurve = true;
            DrawCurve();
        }

        private void CommitCurve()
        {
            if (!_dirtyCurve) return;
            _dirtyCurve = false;
            if (_dragOwner != _plot || !_dragNeedsRender) ParametersChanged();
        }

        private static Polyline BuildSplinePolyline(IList<int[]> pts, Brush stroke, double thickness, DoubleCollection dash, double opacity)
        {
            int n = pts.Count;
            var k = new double[n];
            var u = new double[n];
            for (int j = 1; j < n - 1; j++)
            {
                double a = pts[j - 1][0], b = pts[j][0], c = pts[j + 1][0];
                double t = (b - a) / (c - a), p = 2 + t * k[j - 1];
                k[j] = (t - 1) / p;
                u[j] = (6 * ((pts[j + 1][1] - pts[j][1]) / (c - b) - (pts[j][1] - pts[j - 1][1]) / (b - a)) / (c - a) - t * u[j - 1]) / p;
            }
            for (int j = n - 2; j >= 0; j--) k[j] = k[j] * k[j + 1] + u[j];
            var shape = new Polyline { Stroke = stroke, StrokeThickness = thickness, Opacity = opacity };
            if (dash != null) shape.StrokeDashArray = dash;
            int x0 = pts[0][0], y0 = pts[0][1];
            if (x0 > 0) shape.Points.Add(new Point(PlotPad, PlotPad + (255 - y0)));
            for (int j = 1; j < n; j++)
            {
                int a = pts[j - 1][0], b = pts[j][0];
                for (int x = a; x <= b; x++)
                {
                    double t = (x - a) / (double)(b - a), s = 1 - t;
                    double y = pts[j - 1][1] * s + pts[j][1] * t + ((s * s * s - s) * k[j - 1] + (t * t * t - t) * k[j]) * (b - a) * (b - a) / 6.0;
                    double cy = Math.Max(0, Math.Min(255, y));
                    shape.Points.Add(new Point(PlotPad + x, PlotPad + (255 - cy)));
                }
            }
            int xN = pts[n - 1][0], yN = pts[n - 1][1];
            if (xN < 255) shape.Points.Add(new Point(PlotPad + 255, PlotPad + (255 - yN)));
            return shape;
        }

        private void DrawCurve()
        {
            if (_plot == null) return;
            int mode=CurveMode(_region);
            if (!_draggingCurve)
            {
                HighlightSegment(_regions, _region);
                HighlightSegment(_curveModes,mode==2?-1:mode);
                _legacyCurveNote.Visibility=ShowIf(mode==2);
                _knobs["inner"].IsEnabled=CurveMode(0)==0;
                _knobs["outer"].IsEnabled=CurveMode(1)==0;
                _sections["innerSlider"].Visibility=ShowIf(_region==0&&mode==0);
                _sections["outerSlider"].Visibility=ShowIf(_region==1&&mode==0);
                _curveEditor.Visibility=ShowIf(mode==1);
                if (_sections.ContainsKey("magGroup") && _params.detail!=null)
                {
                    _sections["magGroup"].Visibility=ShowIf(mode!=1);
                    _sections["curveMagGroup"].Visibility=ShowIf(mode==1);
                    _sections["magLevels"].Visibility=ShowIf(_params.detail["graded"]==1);
                    _sections["curveMagLevels"].Visibility=ShowIf(_params.detail["curveGraded"]==1);
                }
            }
            if (mode!=1) return;
            _plot.Children.Clear();

            // 1:1 ACR 4x4 grid
            for (int i = 0; i <= 4; i++)
            {
                double pos = PlotPad + PlotSize * i / 4.0;
                _plot.Children.Add(new Line { X1 = PlotPad, Y1 = pos, X2 = PlotPad + PlotSize, Y2 = pos, Stroke = BrLine });
                _plot.Children.Add(new Line { X1 = pos, Y1 = PlotPad, X2 = pos, Y2 = PlotPad + PlotSize, Stroke = BrLine });
            }
            // Diagonal baseline
            _plot.Children.Add(new Line
            {
                X1 = PlotPad, Y1 = PlotPad + PlotSize,
                X2 = PlotPad + PlotSize, Y2 = PlotPad,
                Stroke = BrDim, Opacity = 0.45, StrokeDashArray = new DoubleCollection { 3, 4 }
            });

            var pts = EditablePoints(_region);
            var drawPts = new List<int[]>(pts);
            if (_removingPoint && _point > 0 && _point < drawPts.Count - 1)
                drawPts.RemoveAt(_point);

            _plot.Children.Add(BuildSplinePolyline(drawPts, BrPorcelain, 2.0, null, 1.0));

            for (int j = 0; j < pts.Count; j++)
            {
                if (_removingPoint && j == _point) continue;
                bool isSel = j == _point;
                bool isEnd = j == 0 || j == pts.Count - 1;
                double r = isSel ? 5.5 : (isEnd ? 3.5 : 4.5);
                var knob = new Ellipse
                {
                    Width = 2 * r, Height = 2 * r,
                    Fill = isSel ? BrPorcelain : (isEnd ? BrCanvasBg : BrPorcelain),
                    Stroke = isEnd ? BrPorcelain : BrCanvasBg,
                    StrokeThickness = 1.5
                };
                Canvas.SetLeft(knob, PlotPad + pts[j][0] - r);
                Canvas.SetTop(knob, PlotPad + (255 - pts[j][1]) - r);
                _plot.Children.Add(knob);
            }

            if (_removingPoint)
                _curveReading.Text = "松开删除当前控制点";
            else if (_point >= 0 && _point < pts.Count)
                _curveReading.Text = string.Format("入 {0}   出 {1}   ({2} 个点)", pts[_point][0], pts[_point][1], pts.Count - 2);
            else if (pts.Count > 2 || pts[0][0] != 0 || pts[0][1] != 0 || pts[pts.Count - 1][0] != 255 || pts[pts.Count - 1][1] != 255)
                _curveReading.Text = string.Format("已添加 {0} 个控制点 · 点曲线继续添加", pts.Count - 2);
            else
                _curveReading.Text = "初始直线 · 点曲线任意处添加控制点";
        }
    }
}
