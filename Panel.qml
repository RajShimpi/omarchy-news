import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Headlines bar widget. Service.qml fetches on a timer and sends the
// notifications; this widget (one per monitor) only reads what
// scripts/news wrote:
//   ~/.cache/omarchy/news.json              the headlines
//   ~/.local/state/omarchy/news-read.json   what you opened, when you last looked
// It fetches itself only when you press r or open a stale list.
Panel {
  id: root
  moduleName: "techspawn.news"
  ipcTarget: "techspawn.news"
  manageIpc: true

  readonly property string helper: Qt.resolvedUrl("scripts/news").toString().replace(/^file:\/\//, "")
  readonly property string home: Quickshell.env("HOME")
  readonly property color fg: root.bar ? root.bar.foreground : Commons.Color.foreground
  readonly property color accent: Commons.Color.accent
  readonly property string font: root.bar ? root.bar.fontFamily : Style.font.family

  // Nerd Font (Material Design): md-newspaper, md-refresh, md-pencil, md-check_all.
  readonly property string glyphNews: String.fromCodePoint(0xF0395)
  readonly property string glyphRefresh: String.fromCodePoint(0xF0450)
  readonly property string glyphEdit: String.fromCodePoint(0xF03EB)
  readonly property string glyphReadAll: String.fromCodePoint(0xF012D)

  property var news: ({ at: 0, items: [], topics: [] })
  property var readState: ({ read: {}, readBefore: 0, viewedAt: 0 })
  property string topic: ""        // "" is All
  property int sel: -1             // keyboard/mouse cursor, an index into `stories`
  property real lastLook: 0        // viewedAt as it was when the panel opened
  property real now: Date.now() / 1000

  readonly property var items: news.items || []
  readonly property bool fetching: fetchProc.running
  readonly property string error: news.error || ""

  function isRead(it) {
    var r = readState.read || {}
    return !!r[it.id] || (it.seen || 0) <= (readState.readBefore || 0)
  }
  function inTopic(it, t) { return t === "" || it.topic === t }
  function unreadIn(t) { return items.filter(function(it) { return inTopic(it, t) && !isRead(it) }).length }

  // The bar count: unread headlines that arrived since you last opened the panel.
  readonly property int newCount: items.filter(function(it) { return !isRead(it) && (it.seen || 0) > (readState.viewedAt || 0) }).length

  // Topics and searches in the order of the settings, then anything else in the list.
  readonly property var topics: {
    var out = []
    ;(news.topics || []).concat(items.map(function(it) { return it.topic })).forEach(function(t) {
      if (t && out.indexOf(t) < 0 && items.some(function(it) { return it.topic === t })) out.push(t)
    })
    return out
  }
  readonly property string current: topics.indexOf(topic) >= 0 ? topic : ""

  // All: each topic with its five newest. A topic: everything it has, newest first.
  readonly property var rows: {
    var out = [], n = 0
    function add(it) { out.push({ story: true, item: it, idx: n++, row: out.length }) }
    if (current === "") {
      topics.forEach(function(t) {
        var list = items.filter(function(it) { return it.topic === t })
        if (!list.length) return
        out.push({ story: false, label: t, more: list.length > 5 ? list.length - 5 : 0, row: out.length })
        list.slice(0, 5).forEach(add)
      })
    } else {
      items.filter(function(it) { return it.topic === current }).forEach(add)
    }
    return out
  }
  readonly property var stories: rows.filter(function(r) { return r.story })

  function ago(ts) {
    if (!ts) return ""
    var m = Math.floor((now - ts) / 60)
    return m < 1 ? "just now" : m < 60 ? m + " min ago" : m < 1440 ? Math.floor(m / 60) + " h ago" : Math.floor(m / 1440) + " d ago"
  }

  readonly property string statusText: {
    if (fetching) return "updating…"
    if (!news.at) return error ? "can't reach Google News" : "no headlines yet"
    var s = "updated " + ago(news.at)
    if (error) s = "offline · " + s
    var u = unreadIn("")
    return u ? s + " · " + u + " unread" : s
  }

  function refresh() { if (!fetchProc.running) fetchProc.running = true }

  function openStory(it) {
    if (!it) return
    // Show it as read right away; the helper writes the same to disk.
    var r = {}
    for (var k in (readState.read || {})) r[k] = readState.read[k]
    r[it.id] = now
    readState = { read: r, readBefore: readState.readBefore || 0, viewedAt: readState.viewedAt || 0 }
    Quickshell.execDetached([root.helper, "open", it.url])
    root.close()
  }

  function markAllRead() {
    readState = { read: {}, readBefore: Date.now() / 1000, viewedAt: Date.now() / 1000 }
    Quickshell.execDetached([root.helper, "readall"])
  }

  function setTopic(t) {
    topic = t
    sel = -1
    list.contentY = 0
  }
  function moveTopic(step) {
    var all = [""].concat(topics)
    var i = all.indexOf(current)
    setTopic(all[(i + step + all.length) % all.length])
  }
  function moveSel(dy) {
    if (!stories.length) return
    sel = sel < 0 ? (dy > 0 ? 0 : stories.length - 1) : Math.max(0, Math.min(stories.length - 1, sel + dy))
    Qt.callLater(ensureVisible)
  }
  function ensureVisible() {
    var s = stories[sel]
    var item = s ? rowRepeater.itemAt(s.row) : null
    if (!item) return
    var pad = Style.space(4)
    // The first story of a group brings its header along.
    var top = s.row > 0 && !rows[s.row - 1].story ? rowRepeater.itemAt(s.row - 1).y : item.y
    if (top < list.contentY) list.contentY = Math.max(0, top - pad)
    else if (item.y + item.height > list.contentY + list.height)
      list.contentY = Math.min(Math.max(0, list.contentHeight - list.height), item.y + item.height - list.height + pad)
  }

  onOpenedChanged: {
    now = Date.now() / 1000
    if (root.opened) {
      cacheFile.reload()
      readFile.reload()
      lastLook = readState.viewedAt || 0
      sel = -1
      list.contentY = 0
      // Stale (the service is off, or the laptop just woke up): fetch now.
      if (now - (news.at || 0) > (news.every || 15) * 60 + 60) refresh()
    }
    // Opening and closing both count as a look, so the bar count starts over.
    Quickshell.execDetached([root.helper, "viewed"])
  }

  FileView {
    id: cacheFile
    path: root.home + "/.cache/omarchy/news.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      try { var d = JSON.parse(text()); if (d && d.items) root.news = d } catch (e) {}
      // The read state appears with the first cache; a FileView can't watch a file that didn't exist.
      if (!root.readState.viewedAt) readFile.reload()
    }
  }

  FileView {
    id: readFile
    path: root.home + "/.local/state/omarchy/news-read.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: { try { var d = JSON.parse(text()); if (d) root.readState = d } catch (e) {} }
  }

  // The helper also prints what it wrote, which covers the first run, when
  // there was no cache file yet for the FileView to watch.
  Process {
    id: fetchProc
    command: [root.helper, "fetch"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try { var d = JSON.parse(text); if (d && d.items) root.news = d } catch (e) {}
        cacheFile.reload()
        readFile.reload()
      }
    }
  }

  // Keeps "5 min ago" current, and picks up files created after the shell started.
  Timer {
    interval: 60000; repeat: true; running: true
    onTriggered: {
      root.now = Date.now() / 1000
      if (!root.news.at) cacheFile.reload()
      if (!root.readState.viewedAt) readFile.reload()
    }
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.glyphNews
    tooltipText: root.newCount > 0 ? root.newCount + " new headline" + (root.newCount === 1 ? "" : "s")
      : "Headlines · " + root.statusText
    onPressed: function(b) { root.toggle() }

    Rectangle {
      visible: root.newCount > 0
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.rightMargin: -2
      width: Math.max(height, badge.implicitWidth + 3)
      height: badge.implicitHeight
      radius: height / 2
      color: root.accent
      Text {
        id: badge
        anchors.centerIn: parent
        text: root.newCount > 99 ? "99+" : String(root.newCount)
        color: root.bar ? root.bar.background : Commons.Color.background
        font.family: root.font
        font.pixelSize: Math.max(7, Math.round(Style.font.caption * 0.7))
        font.bold: true
      }
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(520))
    contentHeight: panel.fittedContentHeight(column.implicitHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onMoveRequested: function(dx, dy) {
        if (dx) root.moveTopic(dx)
        else root.moveSel(dy)
      }
      onActivateRequested: if (root.sel >= 0 && root.sel < root.stories.length) root.openStory(root.stories[root.sel].item)
      onTextKey: function(t) {
        if (t === "r") root.refresh()
        else if (t === "m") root.markAllRead()
      }

      Column {
        id: column
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: Style.space(10)

        // ---------- Header ----------
        Item {
          width: parent.width
          implicitHeight: Math.max(hero.implicitHeight, heroButtons.implicitHeight)
          Row {
            id: hero
            spacing: Style.space(14)
            anchors.verticalCenter: parent.verticalCenter
            Text {
              text: root.glyphNews
              color: root.fg; font.family: root.font; font.pixelSize: Style.font.display
              anchors.verticalCenter: parent.verticalCenter
            }
            Column {
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(2)
              Text { text: "Headlines"; color: root.fg; font.family: root.font; font.pixelSize: Style.font.title; font.bold: true }
              Text {
                text: root.statusText.toUpperCase()
                color: root.error && !root.fetching ? Commons.Color.urgent : Qt.darker(root.fg, 1.4)
                font.family: root.font; font.pixelSize: Style.font.caption; font.bold: true; font.letterSpacing: 1.2
              }
            }
          }
          Row {
            id: heroButtons
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(6)
            Button {
              visible: root.unreadIn("") > 0
              iconText: root.glyphReadAll; tooltipText: "Mark all read (m)"
              foreground: root.fg; fontFamily: root.font
              onClicked: root.markAllRead()
            }
            Button {
              iconText: root.glyphRefresh; tooltipText: "Refresh (r)"
              iconSpinning: root.fetching
              foreground: root.fg; fontFamily: root.font
              onClicked: root.refresh()
            }
            Button {
              iconText: root.glyphEdit; tooltipText: "Topics, searches, region and notifications"
              foreground: root.fg; fontFamily: root.font
              onClicked: { Quickshell.execDetached([root.helper, "edit"]); root.close() }
            }
          }
        }

        // ---------- Topic filter ----------
        Flow {
          visible: root.topics.length > 1
          width: parent.width
          spacing: Style.space(6)
          Repeater {
            model: [""].concat(root.topics)
            delegate: Button {
              required property string modelData
              readonly property int unread: root.unreadIn(modelData)
              text: (modelData === "" ? "All" : modelData) + (unread > 0 && modelData !== "" ? "  " + unread : "")
              selected: root.current === modelData
              bordered: true
              fontSize: Style.font.caption
              foreground: root.fg; fontFamily: root.font
              onClicked: root.setTopic(modelData)
            }
          }
        }

        // ---------- Headlines ----------
        Flickable {
          id: list
          width: parent.width
          height: Math.min(listCol.implicitHeight, Style.space(460))
          contentHeight: listCol.implicitHeight
          clip: true
          boundsBehavior: Flickable.StopAtBounds

          Column {
            id: listCol
            width: list.width
            spacing: Style.space(4)

            Repeater {
              id: rowRepeater
              model: root.rows
              delegate: Item {
                id: row
                required property var modelData
                width: listCol.width
                implicitHeight: row.modelData.story ? card.implicitHeight : header.implicitHeight + Style.space(4)

                // Group header (All view): click to see the whole topic.
                PanelSectionHeader {
                  id: header
                  visible: !row.modelData.story
                  anchors.bottom: parent.bottom
                  text: row.modelData.story ? "" : row.modelData.label.toUpperCase() + (row.modelData.more ? "   +" + row.modelData.more + " MORE" : "")
                  foreground: root.fg; fontFamily: root.font
                  MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.setTopic(row.modelData.label)
                  }
                }

                CursorSurface {
                  id: card
                  visible: row.modelData.story
                  width: parent.width
                  implicitHeight: row.modelData.story ? cardCol.implicitHeight + Style.space(12) : 0
                  hasCursor: row.modelData.story && root.sel === row.modelData.idx
                  foreground: root.fg
                  readonly property var it: row.modelData.story ? row.modelData.item : ({})
                  readonly property bool unread: row.modelData.story && !root.isRead(card.it)
                  readonly property bool fresh: card.unread && (card.it.seen || 0) > root.lastLook

                  // Unread: a dot, in the accent colour when it came in since you last looked.
                  Rectangle {
                    visible: card.unread
                    width: Style.space(6); height: width; radius: width / 2
                    x: Style.space(8)
                    y: cardCol.y + Math.round(titleText.font.pixelSize * 0.62 - height / 2)
                    color: card.fresh ? root.accent : Qt.darker(root.fg, 1.6)
                  }

                  Column {
                    id: cardCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: Style.space(20)
                    anchors.rightMargin: Style.space(10)
                    spacing: Style.space(2)

                    Text {
                      id: titleText
                      width: parent.width
                      text: card.it.title || ""
                      textFormat: Text.PlainText
                      wrapMode: Text.Wrap
                      maximumLineCount: 2
                      elide: Text.ElideRight
                      color: card.unread ? root.fg : Qt.darker(root.fg, 1.35)
                      font.family: root.font; font.pixelSize: Style.font.bodySmall; font.bold: card.unread
                    }
                    Text {
                      width: parent.width
                      text: [card.it.source || "", root.ago(card.it.at)].filter(function(x) { return x !== "" }).join("  ·  ")
                      textFormat: Text.PlainText
                      elide: Text.ElideRight
                      color: Qt.darker(root.fg, 1.5)
                      font.family: root.font; font.pixelSize: Style.font.caption
                    }
                  }

                  MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: if (row.modelData.story) root.sel = row.modelData.idx
                    onClicked: root.openStory(card.it)
                  }
                }
              }
            }

            Text {
              visible: root.stories.length === 0
              width: listCol.width
              horizontalAlignment: Text.AlignHCenter
              wrapMode: Text.Wrap
              topPadding: Style.space(10); bottomPadding: Style.space(10)
              text: root.fetching ? "Fetching headlines…"
                : root.error ? "Can't reach Google News right now. Press r to try again."
                : (root.news.topics || []).length === 0 && root.news.at ? "No topics or searches set. Click the pencil to add some."
                : "No headlines yet. Press r to fetch them."
              color: Qt.darker(root.fg, 1.5); font.family: root.font; font.pixelSize: Style.font.bodySmall
            }
          }
        }

        Text {
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          wrapMode: Text.Wrap
          text: "Google News · j/k move · Enter open · h/l topics · r refresh · m mark all read"
          color: Qt.darker(root.fg, 1.9); font.family: root.font; font.pixelSize: Style.font.caption
        }
      }
    }
  }
}
