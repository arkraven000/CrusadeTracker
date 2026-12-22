# Table template

`save_template.json` is the plain table used for `dist/CrusadeTracker.json`. The build adds the tracker block to it.

To use another scene, save it in Tabletop Simulator, copy the file here as `save_template.json`, and clear
`LuaScript`, `LuaScriptState` and `XmlUI`. The build replaces `ObjectStates`.
