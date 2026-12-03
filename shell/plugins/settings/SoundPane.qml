import QtQuick
import Quickshell
import Quickshell.Services.Pipewire
import qs.Commons
import qs.Commons as Commons
import "../panels/audio/Model.js" as AudioModel

// Output and input through Pipewire, with the same device filtering, default
// switching and DSP-aware volume target as the audio panel.
SettingsPage {
  id: pane

  readonly property var nodes: Pipewire.nodes ? Pipewire.nodes.values : []
  readonly property var sink: Pipewire.defaultAudioSink
  readonly property var source: Pipewire.defaultAudioSource

  property var sinkAvailability: ({})
  property var sourceAvailability: ({})
  property var outputs: []
  property var inputs: []
  property string volumeSinkName: ""

  // The node loudness lives on: behind a speaker tuning or EasyEffects sink it
  // is the hardware output, as the volume keys resolve it.
  readonly property var volumeSink: {
    if (sink && volumeSinkName !== "" && volumeSinkName !== String(sink.name)) {
      for (var i = 0; i < nodes.length; i++) {
        var node = nodes[i]
        if (node && node.isSink && !node.isStream && node.audio && String(node.name) === volumeSinkName) return node
      }
    }
    return sink
  }

  readonly property bool inputViaWpctl: UntypedInput.active
  readonly property bool hasInput: inputViaWpctl ? UntypedInput.known : !!(source && source.audio)
  readonly property real inputVolume: inputViaWpctl ? UntypedInput.volume : (source && source.audio ? source.audio.volume : 0)
  readonly property bool inputMuted: inputViaWpctl ? UntypedInput.muted : (source && source.audio ? source.audio.muted : false)

  function setInputVolume(value) {
    if (inputViaWpctl) UntypedInput.setVolume(value)
    else if (source && source.audio) source.audio.volume = value
  }

  function setInputMuted(value) {
    if (inputViaWpctl) UntypedInput.setMuted(value)
    else if (source && source.audio) source.audio.muted = value
  }

  function nodeFor(id) {
    for (var i = 0; i < nodes.length; i++)
      if (nodes[i] && nodes[i].id === id) return nodes[i]
    return null
  }

  // Rows carry an id and a name only: Pipewire can remove a node while a
  // delegate holding it is still being torn down.
  function rebuild() {
    var names = nodes.map(function(node) { return node && node.name ? String(node.name) : "" })
    function usable(node) {
      return node && !node.isStream && !AudioNodes.platformHides(node.name, names)
    }
    var sinks = nodes.filter(function(node) { return usable(node) && node.isSink })
    var sources = nodes.filter(function(node) {
      return usable(node) && !node.isSink && node.name !== "quickshell"
        && (AudioModel.isAudioSource(node) || AudioModel.isUntypedSource(node, sourceAvailability))
    })
    function rows(list, availability, current) {
      return AudioModel.availableDevices(list, availability, current).map(function(node) {
        return { id: node.id, label: AudioModel.nodeLabel(node, Commons.I18n.t) }
      })
    }
    outputs = rows(sinks, sinkAvailability, sink)
    inputs = rows(sources, sourceAvailability, source)
  }

  function select(id, input) {
    var node = nodeFor(id)
    if (!node) return
    if (!input) Pipewire.preferredDefaultAudioSink = node
    else if (node.audio) Pipewire.preferredDefaultAudioSource = node
    Quickshell.execDetached([input ? "omarchy-audio-input-set-default" : "omarchy-audio-output-set-default",
      String(node.id), String(node.name)])
  }

  function resolveVolumeSink() {
    var name = sink ? String(sink.name) : ""
    if (name === "" || name.indexOf("alsa_output.") === 0 || name.indexOf("bluez_output.") === 0) volumeSinkName = name
    else sinkRead.refresh()
  }

  onNodesChanged: settle.restart()
  onSinkChanged: { resolveVolumeSink(); settle.restart() }
  onSourceChanged: settle.restart()
  Component.onCompleted: { resolveVolumeSink(); rebuild() }

  Timer {
    id: settle
    interval: 150
    onTriggered: {
      pane.rebuild()
      outputsAvailable.refresh()
      inputsAvailable.refresh()
    }
  }

  PwObjectTracker {
    objects: [pane.sink, pane.source, pane.volumeSink].concat(pane.nodes.filter(function(node) { return node && !node.isStream }))
  }

  CommandRead {
    id: sinkRead
    autostart: false
    command: ["omarchy-audio-output-sink"]
    onRead: function(text) { pane.volumeSinkName = text.trim() }
  }

  CommandRead {
    id: outputsAvailable
    command: ["omarchy-audio-sink-availability"]
    onRead: function(text) { pane.sinkAvailability = AudioModel.parseSinkAvailability(text); pane.rebuild() }
  }

  CommandRead {
    id: inputsAvailable
    command: ["omarchy-audio-sink-availability", "sources"]
    onRead: function(text) { pane.sourceAvailability = AudioModel.parseSinkAvailability(text); pane.rebuild() }
  }

  SettingsGroup {
    heading: Commons.I18n.t("settings.sound.output")
    note: pane.outputs.length === 0 ? Commons.I18n.t("settings.sound.noOutput") : ""

    Repeater {
      model: pane.outputs

      SettingsRow {
        required property var modelData
        readonly property bool current: !!pane.sink && pane.sink.id === modelData.id
        label: modelData.label
        selected: current
        clickable: true
        glyph: String.fromCodePoint(current ? 0xF012C : 0xF04C3)
        onClicked: pane.select(modelData.id, false)
      }
    }
  }

  SettingsGroup {
    visible: !!(pane.volumeSink && pane.volumeSink.audio)

    SettingsRow {
      label: Commons.I18n.t("settings.sound.volume")

      SettingsSlider {
        value: pane.volumeSink && pane.volumeSink.audio ? Math.min(1, pane.volumeSink.audio.volume) : 0
        onMoved: function(value) { if (pane.volumeSink && pane.volumeSink.audio) pane.volumeSink.audio.volume = value }
      }
    }

    SettingsRow {
      label: Commons.I18n.t("settings.sound.mute")

      SettingsSwitch {
        checked: !!(pane.volumeSink && pane.volumeSink.audio && pane.volumeSink.audio.muted)
        onToggled: pane.volumeSink.audio.muted = !pane.volumeSink.audio.muted
      }
    }
  }

  SettingsGroup {
    heading: Commons.I18n.t("settings.sound.input")
    note: pane.inputs.length === 0 ? Commons.I18n.t("settings.sound.noInput") : ""

    Repeater {
      model: pane.inputs

      SettingsRow {
        required property var modelData
        readonly property bool current: !!pane.source && pane.source.id === modelData.id
        label: modelData.label
        selected: current
        clickable: true
        glyph: String.fromCodePoint(current ? 0xF012C : 0xF036C)
        onClicked: pane.select(modelData.id, true)
      }
    }
  }

  SettingsGroup {
    visible: pane.hasInput

    SettingsRow {
      label: Commons.I18n.t("settings.sound.inputVolume")

      SettingsSlider {
        value: Math.min(1, pane.inputVolume)
        onMoved: function(value) { pane.setInputVolume(value) }
      }
    }

    SettingsRow {
      label: Commons.I18n.t("settings.sound.muteInput")

      SettingsSwitch {
        checked: pane.inputMuted
        onToggled: pane.setInputMuted(!pane.inputMuted)
      }
    }
  }
}
