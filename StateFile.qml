import QtQuick
import Quickshell.Io

FileView {
  required property var validate
  property var custom: null
  property bool ready: false
  property bool failed: false
  property var writing: null

  atomicWrites: true
  printErrors: false
  onLoaded: {
    try {
      custom = validate(JSON.parse(text()))
      ready = true
    } catch (error) {
      failed = true
      console.warn("Wallpaper Reel: cannot read", path, error)
    }
  }
  onLoadFailed: error => {
    ready = error === FileViewError.FileNotFound
    failed = !ready
  }
  onSaveFailed: {
    writing = null
    failed = true
  }
  onSaved: {
    failed = false
    const newer = JSON.stringify(writing) !== JSON.stringify(custom)
    writing = null
    if (newer) flush()
  }

  // Only one atomic rename may be in flight, even during rapid keyboard edits.
  function flush() {
    writing = custom
    setText(JSON.stringify(writing) + "\n")
  }

  function save(value) {
    if (!ready) return
    const next = validate(value)
    if (!failed && JSON.stringify(next) === JSON.stringify(custom)) return
    custom = next
    if (!writing) flush()
  }
}
