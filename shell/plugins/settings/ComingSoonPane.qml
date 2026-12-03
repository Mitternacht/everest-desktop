import QtQuick
import qs.Commons as Commons

SettingsPage {
  id: pane

  property string glyph: ""

  SettingsMessage {
    glyph: pane.glyph
    title: Commons.I18n.t("settings.comingSoon")
    detail: Commons.I18n.t("settings.comingSoonDetail")
  }
}
