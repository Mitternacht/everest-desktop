import QtQuick
import Quickshell
import "PaneModel.js" as Model

// Holds one display change on trial. It is applied without saving, saved only
// on keep(), and taken back on revert(), when the countdown runs out, when the
// change fails, or when this goes away with its pane or window.
Item {
  id: root

  property var trial: null
  readonly property bool pending: trial !== null
  readonly property int secondsLeft: trial ? trial.left : 0
  readonly property bool busy: queue.busy
  property string failure: ""

  signal settled()

  visible: false

  // Keeping and reverting are detached, so leaving the pane cannot cut either off.
  function finish(result) {
    trial = result.trial
    if (!result.run) return
    Quickshell.execDetached(result.run)
    after.restart()
  }

  function apply(command) {
    if (pending || queue.busy) return
    failure = ""
    var result = Model.trialStart(command)
    trial = result.trial
    queue.run(result.run)
  }

  function keep() { if (!queue.busy) finish(Model.trialKeep(trial)) }
  function revert() { if (!queue.busy) finish(Model.trialRevert(trial)) }

  Timer {
    interval: 1000
    repeat: true
    running: root.pending && !queue.busy
    onTriggered: {
      var result = Model.trialTick(root.trial)
      if (result.trial) root.trial = result.trial
      else root.finish(result)
    }
  }

  Timer {
    id: after
    interval: 1500
    onTriggered: root.settled()
  }

  CommandQueue {
    id: queue
    onFinished: function(command, code, error) {
      if (code !== 0) {
        root.failure = error.split("\n").pop()
        // Taken back once the queue has let go of the failed command.
        Qt.callLater(root.revert)
      }
      root.settled()
    }
  }

  // A command still applying dies with the queue, so the reload waits for
  // whatever it already did.
  Component.onDestruction: if (pending) Quickshell.execDetached(["bash", "-c", "sleep 1; exec \"$@\"", "bash"].concat(Model.trialRevertCommand()))
}
