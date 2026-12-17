# Optional: start a voice chat from the iPhone

This guide is optional and independent from the Mac modules. It uses only apps that come with iOS: **Shortcuts** and **Vocal Shortcuts** (or **Voice Control**, depending on the iOS version).

> Note: menu names below are in English. On a phone set to Portuguese they appear as **Atalhos**, **Ajustes → Acessibilidade → Atalhos Vocais / Controle por Voz**, and so on. iOS changes these screens often, so look for the closest name.

## Idea

1. Create a shortcut that opens your AI assistant app and starts a voice conversation. Many assistant apps offer a Shortcuts action such as "Start voice chat", or a link that opens voice mode.
2. Bind that shortcut to a spoken phrase with Vocal Shortcuts, so saying the phrase runs it.

## Steps

1. **Check that your assistant app has a voice action.** Open **Shortcuts → +**, search for the app name in the actions list, and look for an action that starts a voice chat. If there is none, **Open App** still opens the app, but does not start listening.
2. **Create the shortcut.** Add that action, name the shortcut (for example "Voice chat") and save.
3. **Test it by tapping** the shortcut in the Shortcuts app.
4. **Bind a phrase.** Go to **Settings → Accessibility → Vocal Shortcuts** (or **Voice Control**), add a shortcut, pick the one from step 2 and record the phrase you want to say, for example "Hey assistant".
5. **Test the phrase.**

## Limits and troubleshooting

- **Locked phone:** what works with the screen locked depends on the iOS version and on the assistant app. Test it yourself; there is no guarantee.
- **If the phrase stops working:** run the shortcut manually in the Shortcuts app. If it works there, record the phrase again in Vocal Shortcuts. If it does not, check whether an update of the assistant app changed or removed its Shortcuts action.
- **Siri answers instead:** choose a phrase different from "Hey Siri" / "Siri".
- Nothing here sends data anywhere by itself; the assistant app follows its own privacy rules.
