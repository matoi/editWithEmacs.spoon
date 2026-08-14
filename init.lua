---

local obj={}

obj.__index = obj

-- metadata for all spoons
obj.name = "editWithEmacs"
obj.version = "0.2"
obj.author = "Daniel German <dmg@uvic.ca> and  Jeremy Friesen <emacs@jeremyfriesen.com>"
obj.homepage = "https://github.com/dmgerman/editWithEmacs.spoon"
obj.license = "MIT - https://opensource.org/licenses/MIT"

-- Additional local variables for managing the state of editing.

-- the current instance of Emacs
obj.currentEmacs = nil

-- the current non-Emacs window from which we will begin editing
obj.currentWindow = nil

-- The command to invoke
-- make it non-blocking
obj.openEditorShellCommand = "emacsclient -e '(hammerspoon-edit-begin)' --create-frame -n"

-- The name of the Emacs application
obj.emacsAppName = "Emacs"

-- Timing values used to let clipboard/focus changes settle.
obj.clipboardDelayMicros = 200000
obj.focusDelayMicros = 150000

-- Complete pasteboard contents before editWithEmacs took control.
obj.previousClipboardData = nil
obj.clipboardSaved = false

-- Sentinel placed on the clipboard before requesting transfer text.
obj.transferClipboardSentinel = nil

-- Clipboard text currently being edited in Emacs.
obj.currentTransferContents = nil

-- Whether the current session edits the whole field.
obj.currentEditEverything = nil

-- Enable verbose logging for troubleshooting.
obj.debugLogging = true

require ("hs.ipc")

function obj:log(message)
   if self.debugLogging then
      print("editWithEmacs: " .. message)
   end
end

local function safeWindowTitle(window)
   if not window then
      return ""
   end

   local ok, title = pcall(function() return window:title() end)
   if ok and title then
      return title
   end

   return ""
end

local function safeApplicationName(application)
   if not application then
      return nil
   end

   local ok, name = pcall(function() return application:name() end)
   if ok and name and name ~= "" then
      return name
   end

   ok, name = pcall(function() return application:title() end)
   if ok and name and name ~= "" then
      return name
   end

   return nil
end

local function isEmacsWindow(window, emacsAppName)
   if not window then
      return false
   end

   local ok, application = pcall(function() return window:application() end)
   if not ok then
      return false
   end

   return safeApplicationName(application) == emacsAppName
end

function obj:saveClipboard()
   self.previousClipboardData = hs.pasteboard.readAllData()
   self.clipboardSaved = true
end

function obj:generateTransferClipboardSentinel()
   self.transferClipboardSentinel = string.format("__editWithEmacs_sentinel__%s__%s", hs.host.uuid(), hs.timer.absoluteTime())
end

function obj:markTransferClipboardSentinel()
   self:generateTransferClipboardSentinel()
   hs.pasteboard.setContents(self.transferClipboardSentinel)
   hs.timer.usleep(self.clipboardDelayMicros)
end

function obj:clipboardContainsTransferSentinel()
   return hs.pasteboard.getContents() == self.transferClipboardSentinel
end

function obj:restoreClipboard()
   if not self.clipboardSaved then
      self:log("clipboard restore ignored: no clipboard was saved")
      return false
   end

   local contents = self.previousClipboardData or {}
   local ok
   if next(contents) == nil then
      ok = hs.pasteboard.clearContents()
   else
      ok = hs.pasteboard.writeAllData(contents)
   end

   if not ok then
      self:log("clipboard restore failed")
   end
   return ok
end

function obj:copyTextToClipboard(everything)
   self:log("requesting transfer text via " .. (everything and "copy-all" or "cut-selection"))
   self:markTransferClipboardSentinel()

   if everything then
      hs.eventtap.keyStroke({"cmd"}, "a")
      hs.timer.usleep(self.clipboardDelayMicros)
      hs.eventtap.keyStroke({"cmd"}, "c")
   else
      hs.eventtap.keyStroke({"cmd"}, "x")
   end

   hs.timer.usleep(self.clipboardDelayMicros)

   if self:clipboardContainsTransferSentinel() then
      if everything then
         self:log("clipboard unchanged after copy-all; treating source as empty")
         self.currentTransferContents = ""
         return true
      end

      self:log("clipboard unchanged after cut-selection")
      return false
   end

   self.currentTransferContents = hs.pasteboard.getContents() or ""
   self:log("captured transfer text")
   return true
end

function obj:restoreTransferText()
   if self.currentTransferContents == nil then
      self:log("no transfer text available to restore")
      return
   end

   self:log("restoring transferred text to source application")
   hs.pasteboard.setContents(self.currentTransferContents)
   hs.timer.usleep(self.clipboardDelayMicros)
   hs.eventtap.keyStroke({"cmd"}, "v")
   hs.timer.usleep(self.clipboardDelayMicros)
end

function obj:focusSourceWindow(actionDescription)
   if self.currentEditEverything == nil then
      self:log(actionDescription .. " ignored: no active session")
      hs.alert("No active edit session")
      self:resetState()
      return false
   end

   if not self.currentWindow then
      self:log(actionDescription .. " failed: source window missing")
      hs.alert("No current window active")
      self:restoreClipboard()
      self:resetState()
      return false
   end

   if not self.currentWindow:focus() then
      self:log(actionDescription .. " failed: source window no longer focusable")
      hs.alert("Window to send back text does not exist any more")
      self:restoreClipboard()
      self:resetState()
      return false
   end

   hs.timer.usleep(self.focusDelayMicros)
   return true
end

function obj:resetState()
   self:log("resetting edit session state")
   self.currentEmacs = nil
   self.currentWindow = nil
   self.currentEditEverything = nil
   self.currentTransferContents = nil
   self.transferClipboardSentinel = nil
   self.previousClipboardData = nil
   self.clipboardSaved = false
end

if not hs.ipc.cliStatus() then
   hs.alert("hs is not installed.. Installing in default location.. This might not work for M1 emacs")
   -- if this fails, try to install to a different location
   -- e.g. hs.ipc.cliInstall('/Users/<yourusername>/bin') and
   -- add the directory to your path
   hs.ipc.cliInstall()
   if not hs.ipc.cliStatus() then
      hs.alert("Unable to install ipc module in /usr/local. editWithEmacs will not function.")
      print("\n\neditWithEmacs: unable to install ipc module. You might have to do it manually. This works for M1 macs.",
            "Make sure you can execute hs from command line. See documentation of hs.ipc\n",
            "For example: at /usr/local/bin do\n",
            "sudo ln -s /Applications/Hammerspoon.app/Contents/Frameworks/hs/hs .\n",
            "\n")
      return obj
   end
end

-- Open the editor and give it focus.
function obj:openEditor()
   if not self.currentEmacs then
      self:log("openEditor failed: Emacs application reference missing")
      hs.alert("No " .. self.emacsAppName .. " window found")
      return false
   end

   self:log("launching editor command: " .. self.openEditorShellCommand)
   local ok, _, _, rc = hs.execute(self.openEditorShellCommand, true)
   if not ok or rc ~= 0 then
      self:log("openEditor failed: launch command returned " .. tostring(rc))
      hs.alert("Unable to start " .. self.emacsAppName)
      return false
   end

   hs.timer.usleep(self.focusDelayMicros)

   self.currentEmacs = hs.application.find(self.emacsAppName) or self.currentEmacs
   if not self.currentEmacs then
      self:log("openEditor failed: Emacs not found after launch")
      hs.alert("Unable to find " .. self.emacsAppName .. " after launch")
      return false
   end

   if not self.currentEmacs:activate() then
      self:log("openEditor failed: unable to activate Emacs")
      hs.alert("Unable to focus " .. self.emacsAppName)
      return false
   end

   self:log("Emacs activated successfully")
   return true
end

-- Begin the edit with Emacs experience
function obj:beginEditing(everything)
   -- everything: if true, do the equivalent of Ctrl-A
   ---            select everything
   self:log("beginEditing requested for " .. (everything and "entire field" or "selection"))

   if self.currentEditEverything ~= nil then
      self:log("beginEditing rejected: session already active")
      hs.alert("An edit session is already active")
      return
   end

   local w = hs.window.focusedWindow()
   if not w then
      self:log("beginEditing failed: no focused window")
      hs.alert("No focused window found. Ignoring request")
      self:resetState()
      return
   end

   if isEmacsWindow(w, self.emacsAppName) then
      self:log("beginEditing ignored because focused window is already Emacs")
      hs.alert("🤔 already in " .. self.emacsAppName .. ". Ignoring request")
      return
   end

   local sourceApp = w:application()
   local sourceAppName = safeApplicationName(sourceApp) or "Unknown Application"
   local sourceWindowTitle = safeWindowTitle(w)

   self.currentEmacs = hs.application.find(self.emacsAppName)
   if not self.currentEmacs then
      self:log("beginEditing failed: Emacs application not found")
      hs.alert("No " .. self.emacsAppName .. " window found. Ignoring request")
      self:resetState()
      return
   end

   self.currentWindow = w
   self.currentEditEverything = everything
   self:saveClipboard()
   self:log("captured source window '" .. sourceWindowTitle .. "' from " .. sourceAppName)

   if not self:copyTextToClipboard(everything) then
      local action = everything and "copy all text" or "cut the current selection"
      self:log("beginEditing failed: unable to " .. action)
      hs.alert("Unable to " .. action .. ". Check that text is selected and the app allows clipboard access.")
      self:restoreClipboard()
      self:resetState()
      return
   end

   hs.notify.new({title=sourceAppName, informativeText="«" .. sourceWindowTitle .. "»", subTitle="Editing in " .. self.emacsAppName}):send()
   if not self:openEditor() then
      if not everything and self.currentWindow and self.currentWindow:focus() then
         self:log("editor launch failed; restoring removed selection")
         hs.timer.usleep(self.focusDelayMicros)
         self:restoreTransferText()
      end
      self:restoreClipboard()
      self:resetState()
      return
   end

   self:log("beginEditing completed successfully")
end

function obj:bindHotkeys(mapping)
   local def = {
      edit_selection = function() self:beginEditing(false) end,
      edit_all       = function() self:beginEditing(true) end
   }
   local descriptions = {
      edit_selection = "Edit selection with Emacs [Emacs]",
      edit_all       = "Edit all text with Emacs [Emacs]"
   }

   -- Bind hotkeys manually with descriptions instead of using bindHotkeysToSpec
   for name, spec in pairs(mapping) do
      if def[name] then
         hs.hotkey.bind(spec[1], spec[2], descriptions[name] or ("Edit with Emacs [Emacs]"), def[name])
      end
   end
end

function obj:endEditing(_)
   -- the text is in the clipboard
   -- enable the original window and see what happens
   -- this is usually run by emacs using hs

   local everything = self.currentEditEverything

   self:log("endEditing requested")

   if not self:focusSourceWindow("endEditing") then
      return
   end

   if everything then
      self:log("returning edited contents to entire field")
      hs.eventtap.keyStroke({"cmd"}, "a")
      hs.timer.usleep(self.clipboardDelayMicros)
   else
      self:log("returning edited contents to previous selection")
   end

   hs.eventtap.keyStroke({"cmd"}, "v")
   hs.timer.usleep(self.clipboardDelayMicros)

   self:restoreClipboard()
   self:resetState()
   self:log("endEditing completed successfully")
end

function obj:cancelEditing(_)
   local everything = self.currentEditEverything

   self:log("cancelEditing requested")

   if not self:focusSourceWindow("cancelEditing") then
      return
   end

   if not everything then
      self:log("cancelEditing restoring removed selection")
      self:restoreTransferText()
   else
      self:log("cancelEditing leaving original field contents unchanged")
   end

   self:restoreClipboard()
   self:resetState()
   self:log("cancelEditing completed successfully")
end

print("Finished loading editWithEmacs.spoon" )

return obj
