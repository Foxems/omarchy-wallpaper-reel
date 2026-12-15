import QtQuick
import qs.Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "foxems.wallpaper-reel"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight
  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰋩"
    tooltipText: strings.t("barHint")
    onPressed: mouseButton => {
      if (mouseButton === Qt.LeftButton)
        root.bar.run("omarchy-shell foxems.wallpaper-reel open")
      else if (mouseButton === Qt.RightButton)
        root.bar.run("omarchy-shell foxems.wallpaper-reel togglePause")
      else if (mouseButton === Qt.MiddleButton)
        root.bar.run("omarchy-shell foxems.wallpaper-reel toggleMute")
    }
  }
}
