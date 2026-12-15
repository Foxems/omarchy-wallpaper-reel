import QtQuick
import qs.Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "foxems.wallpaper-reel"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰋩"
    tooltipText: "Wallpaper Reel"
    onPressed: mouseButton => {
      if (mouseButton === Qt.LeftButton)
        root.bar.run("omarchy-shell foxems.wallpaper-reel open")
    }
  }
}
