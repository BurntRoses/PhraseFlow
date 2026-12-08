using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Shapes;
using PathShape=Microsoft.UI.Xaml.Shapes.Path;
using W=System.Windows;
using WM=System.Windows.Media;

namespace PhraseFlow;
// One hand-drawn 24-unit family for the shell and the independent WPF capsule.
// Paths are local product assets. OS drawing, hit testing and automation remain native.
internal static class FlowDrawing {
    internal const string Voice="\uE720", Mark="brand", Page="page", Model="model", Tick="tick", Arrow="arrow", SoundFile="audio-file", Lock="lock", Keys="keys", Find="find", Mic="mic", Quote="quote", MoreCircle="more-circle", External="external", Link="link";
    static string Outline(string key)=>key switch{
        Voice=>"M3,10 V14 M7.5,6 V18 M12,2.5 V21.5 M16.5,7.5 V17 M21,10.5 V14.5",
        Mark=>"M3,11 V14 M7.5,6.5 V16.5 M12,2.5 V21.5 M16.5,9 V18.5 M21,10.7 V14.4",
        "\uE81C"=>"M3,7 V12 H8 M3.6,11 A8.5,8.5 0 1 1 5.1,17 M12,7 V12 L15.4,14.2",
        "\uE82D"=>"M5.1,19.5 V5.6 Q5.1,3.7 7.2,3.7 H19 V18.3 H7.5 Q5.1,18.3 5.1,20 Q5.1,21 7.6,21 H19 M9,8 H15 M9,11.5 H13.5",
        "\uE713"=>"M3,6 H11 M15.5,6 H21 M3,12 H6.5 M11,12 H21 M3,18 H13.5 M18,18 H21 M15.5,6 A2.25,2.25 0 1 1 11,6 A2.25,2.25 0 1 1 15.5,6 M11,12 A2.25,2.25 0 1 1 6.5,12 A2.25,2.25 0 1 1 11,12 M18,18 A2.25,2.25 0 1 1 13.5,18 A2.25,2.25 0 1 1 18,18",
        "\uE8E5" or "\uE8B5"=>"M12,3 V14 M7.8,10 L12,14.3 L16.2,10 M4,14.7 V18.5 Q4,20 6,20 H18 Q20,20 20,18.5 V14.7",
        "\uE70F"=>"M4.3,19.7 L5.3,14.6 L16,3.9 Q17.4,2.5 18.7,3.8 L20.1,5.2 Q21.4,6.5 20,7.9 L9.3,18.6 Z M14.6,5.4 L18.6,9.4",
        "\uE711"=>"M6.8,6.8 L17.2,17.2 M17.2,6.8 L6.8,17.2",
        "\uE712"=>"M4.4,12 H4.8 M11.8,12 H12.2 M19.2,12 H19.6",
        "\uE710"=>"M12,4.5 V19.5 M4.5,12 H19.5",
        "\uE8C8"=>"M9,7.5 V5 Q9,3.3 10.7,3.3 H15.3 L20,8 V15 Q20,16.8 18.4,16.8 H16 M15,3.7 V8.2 H19.7 M4.5,8.3 H11.4 L15.6,12.5 V19 Q15.6,20.7 14,20.7 H5.2 Q3.7,20.7 3.7,19 V10 Q3.7,8.3 4.5,8.3 Z",
        "\uE74D"=>"M4.5,6.5 H19.5 M9,6 V4 H15 V6 M6.4,7 L7.4,19 Q7.6,20.5 9.2,20.5 H14.8 Q16.4,20.5 16.6,19 L17.6,7 M10,10 V16 M14,10 V16",
        "\uE7A7"=>"M8.3,4.7 L3.8,9.1 L8.3,13.5 M4.1,9.1 H13.4 Q19.5,9.1 19.5,14.6 Q19.5,20 13.7,20 H9.8",
        "\uE768"=>"M7,4.7 L19.3,12 L7,19.3 Z", "\uE71A"=>"M6.5,6.5 H17.5 V17.5 H6.5 Z",
        "\uE70D"=>"M6,9 L12,15 L18,9", "\uE70E"=>"M6,15 L12,9 L18,15", "\uE76B"=>"M14.8,5.5 L8.2,12 L14.8,18.5", "\uE76C"=>"M9,5.5 L15.6,12 L9,18.5",
        SoundFile=>"M5,3.4 H13.8 L19.4,9 V19 Q19.4,20.7 17.7,20.7 H6.5 Q4.6,20.7 4.6,19 V5 Q4.6,3.4 5,3.4 Z M13.2,3.9 V9.5 H18.9 M8,14 V16 M11,11.8 V17.6 M14,13.7 V16 M17,14.7 V15.4",
        Page=>"M6.5,3.5 H17.5 Q19.3,3.5 19.3,5.3 V18.7 Q19.3,20.5 17.5,20.5 H6.5 Q4.7,20.5 4.7,18.7 V5.3 Q4.7,3.5 6.5,3.5 Z M8,9 H15.5 M8,13 H14",
        Model=>"M5.4,7.7 H18.6 L21.2,15.5 V18 Q21.2,19 19.7,19 H4.3 Q2.8,19 2.8,18 V15.5 Z M3.6,15 H20.4 M7,11.1 H10 M15.7,17 H17.6",
        Tick=>"M4.3,12.7 L9.6,17.6 L19.8,6.7", Arrow=>"M4,12 H19 M14,6.5 L19.5,12 L14,17.5", Lock=>"M7.7,10 V8.3 A4.3,4.3 0 1 1 16.3,8.3 V10 M6,10.5 H18 Q19,10.5 19,12 V19 Q19,20.3 17.5,20.3 H6.5 Q5,20.3 5,19 V12 Q5,10.5 6,10.5 Z M12,14 V16.7",
        External=>"M11,4 H6 Q3.5,4 3.5,6.5 V17.5 Q3.5,20 6,20 H17 Q19.5,20 19.5,17.5 V13 M13,3.5 H20.5 V11 M20,4 L10,14",
        Link=>"M10,8 L12.9,5.1 A4.2,4.2 0 0 1 19,11 L16.1,13.9 A4.2,4.2 0 0 1 10.2,14 M14,16 L11.1,18.9 A4.2,4.2 0 0 1 5,13 L7.9,10.1 A4.2,4.2 0 0 1 13.8,10",
        Find=>"M16.1,15.8 L21,20.8 M17.5,10.3 A7.2,7.2 0 1 1 3.1,10.3 A7.2,7.2 0 1 1 17.5,10.3 Z",
        Mic=>"M8.8,6.3 A3.2,3.2 0 0 1 15.2,6.3 V12 A3.2,3.2 0 0 1 8.8,12 Z M5.7,11.7 V12 A6.3,6.3 0 0 0 18.3,12 V11.7 M12,18.3 V21 M9.3,21 H14.7",
        Quote=>"M9.4,5.5 C5.2,7.9 3.5,11 4,15.4 Q4.5,18.1 7.5,17.7 Q10.1,17.1 9.8,14.5 Q9.6,12.1 6.7,12.2 Q7.1,9.5 10,7 M19.7,5.5 C15.5,7.9 13.8,11 14.3,15.4 Q14.8,18.1 17.8,17.7 Q20.4,17.1 20.1,14.5 Q19.9,12.1 17,12.2 Q17.4,9.5 20.3,7",
        MoreCircle=>"M21,12 A9,9 0 1 1 3,12 A9,9 0 1 1 21,12 Z M7.4,12 H7.8 M11.8,12 H12.2 M16.2,12 H16.6",
        Keys=>"M3.5,6 H20.5 Q22,6 22,7.5 V16.5 Q22,18 20.5,18 H3.5 Q2,18 2,16.5 V7.5 Q2,6 3.5,6 Z M6,10 H6.5 M10,10 H10.5 M14,10 H14.5 M17.8,10 H18.3 M8,14 H16",
        _=>throw new ArgumentException("Unmapped drawing: "+key)};
    static double Weight(string key)=>key==Mark?3.15:key=="\uE712"?2.8:key==Voice?2.3:1.65;
    internal static Viewbox Icon(string key,double size=18,string tone="Ink"){
        var path=new PathShape{Data=(Geometry)Microsoft.UI.Xaml.Markup.XamlBindingHelper.ConvertValue(typeof(Geometry),Outline(key)),StrokeThickness=Weight(key),StrokeStartLineCap=PenLineCap.Round,StrokeEndLineCap=PenLineCap.Round,StrokeLineJoin=PenLineJoin.Round};var g=new Grid{Width=24,Height=24};g.Children.Add(path);var icon=new Viewbox{Child=g,Tag=path,Width=size,Height=size,VerticalAlignment=VerticalAlignment.Center,IsHitTestVisible=false};Tone(icon,tone);AutomationProperties.SetAccessibilityView(icon,Microsoft.UI.Xaml.Automation.Peers.AccessibilityView.Raw);return icon;
    }
    internal static void Tone(Viewbox icon,string tone)=>((PathShape)icon.Tag).Style=(Style)Application.Current.Resources["PFGlyph"+tone];
    internal static W.FrameworkElement CapsuleIcon(string key,WM.Brush brush,double size=16){var path=new System.Windows.Shapes.Path{Data=WM.Geometry.Parse(Outline(key)),Stroke=brush,StrokeThickness=Weight(key),StrokeStartLineCap=WM.PenLineCap.Round,StrokeEndLineCap=WM.PenLineCap.Round,StrokeLineJoin=WM.PenLineJoin.Round};var g=new System.Windows.Controls.Grid{Width=24,Height=24};g.Children.Add(path);return new System.Windows.Controls.Viewbox{Child=g,Width=size,Height=size,VerticalAlignment=W.VerticalAlignment.Center,IsHitTestVisible=false};}
}
