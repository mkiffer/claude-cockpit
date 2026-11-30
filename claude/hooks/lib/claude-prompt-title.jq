# A transcript line's user message as one line of text: the title of a conversation.
# Used with `jq -L <lib> 'include "claude-prompt-title"; ...'` by
# pickers/claude-launcher.sh and sessions/claude-tab-label.sh.
#
# Content is either a string or an array of parts, of which only the text parts count.
# Tags (<command-name> and friends) are stripped and whitespace collapsed. A session
# that opened with a local slash command reads "(local command session)".
def prompt_title:
  (if (.message.content | type) == "string"
   then .message.content
   else ([.message.content[]? | select(.type == "text") | .text] | join(" "))
   end) // ""
  | gsub("<[^>]*>"; "")
  | gsub("[[:space:]]+"; " ")
  | if test("Caveat: The messages below") then "(local command session)" else . end
  | ltrimstr(" ");
