import QtQuick
import Quickshell.Io

// The one place that notifies (bar widgets run once per monitor). Every
// minute `news auto` fetches when everyMinutes have passed (settings in
// ~/.config/omarchy/news.json), sends one notification for headlines it has
// not seen before, and the daily digest once its time has come.
Item {
  id: root
  readonly property string helper: Qt.resolvedUrl("scripts/news").toString().replace(/^file:\/\//, "")

  Process { id: auto; command: [root.helper, "auto"] }

  // Give the network a moment after login or a shell restart, then check every minute.
  Timer {
    interval: 20000; running: true
    onTriggered: { if (!auto.running) auto.running = true; tick.running = true }
  }
  Timer { id: tick; interval: 60000; repeat: true; onTriggered: if (!auto.running) auto.running = true }
}
