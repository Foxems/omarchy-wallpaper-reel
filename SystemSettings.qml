pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons

ColumnLayout {
  id: panel
  required property var manager
  readonly property var tr: manager.strings
  property var stats: null
  function number(n) { return Commons.I18n.formatNumber(n,1) }
  Process {
    command: ["python3","-I","-B",decodeURIComponent(String(Qt.resolvedUrl("decoder.py")).slice(7)),"--live"]
    running: panel.manager.measuring
    stdout: SplitParser {
      onRead: line => {
        try { panel.stats = JSON.parse(line) }
        catch (_) { panel.stats = {status:"unconfirmed"} }
      }
    }
    onExited: panel.stats = null
  }
  Label { text: panel.tr.t("diagnostics"); font.bold: true }
  Label {
    Layout.fillWidth: true
    wrapMode: Text.Wrap
    text: panel.stats?.rss ? panel.tr.t("stats").arg(panel.number(panel.stats.cpu))
        .arg(panel.number(panel.stats.rss/1048576)).arg(panel.stats.vram == null ? "—" : panel.number(panel.stats.vram/1024))
        : panel.tr.t(panel.stats?.status || "sampling")
  }
  Label {
    Layout.fillWidth: true
    wrapMode: Text.Wrap
    visible: !!panel.stats?.rss
    text: panel.tr.t(panel.stats?.status || "unconfirmed")
  }
  Repeater {
    model: panel.manager.layers
    Label {
      required property var modelData
      Layout.fillWidth: true
      wrapMode: Text.Wrap
      text: !modelData ? "" : panel.tr.t("displayStatus").arg(modelData.connector)
          .arg(panel.tr.t(modelData.pauseReason || modelData.soundReason || (modelData.failed ? "broken" : modelData.prepared ? "active" : "starting")))
          .arg(modelData.row?.kind === "motion" ? panel.number(modelData.measuredFps)+" FPS" : panel.tr.t(modelData.row?.kind || "missing"))
          .arg(modelData.method ? panel.tr.t(modelData.method) : "")
    }
  }
  Label { text: panel.tr.t("cache"); font.bold: true }
  Label {
    Layout.fillWidth: true
    wrapMode: Text.Wrap
    text: panel.tr.t("cacheHelp").arg(panel.manager.cacheBytes < 0 ? "…" : panel.number(panel.manager.cacheBytes/1048576))
  }
  Flow {
    Layout.fillWidth: true
    spacing: Style.space(4)
    Action {
      label: panel.tr.t("autoClean")
      selected: panel.manager.prefs.autoClean === true
      onTriggered: panel.manager.save({autoClean:!selected})
    }
    Action {
      filled: true
      label: panel.tr.t("cleanCache")
      enabled: panel.manager.cacheBytes > 0 && !panel.manager.loading && !panel.manager.progress
      onTriggered: panel.manager.cache("clear")
    }
    Action { label: panel.tr.t("rescan"); onTriggered: panel.manager.retry() }
  }
}
